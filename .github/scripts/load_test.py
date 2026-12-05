#!/usr/bin/env python3
"""Load-tests the API and checks that it reaches the database only through
Supabase's connection pooler (Supavisor).

Sends GET requests to $API_URL$LOAD_PATH from $CONCURRENCY workers for
$DURATION seconds. Before, during (every $SAMPLE_INTERVAL seconds) and after
the run it counts the database's client connections in pg_stat_activity,
through $DATABASE_URL with psql.

Fails when a response isn't a 2xx (or a request fails), or when the
connections of the API's role that don't come through the pooler grow by more
than $MAX_GROWTH during the run: those would be direct connections, the ones
Supabase limits. Writes a report to $GITHUB_STEP_SUMMARY when it's set, and
the run's numbers to $RESULTS_DIR/results.json (default: the current folder),
which load_test_report.py and load_test_board.py read.

Uses only the standard library and psql, so it runs on a bare runner.
"""

from __future__ import annotations

import http.client
import json
import os
import subprocess
import sys
import threading
import time
from collections import Counter
from dataclasses import dataclass, field
from datetime import UTC, datetime
from pathlib import Path
from urllib.parse import unquote, urlsplit

POOLER = os.getenv("POOLER_APPLICATION_NAME", "Supavisor")

CONNECTIONS_QUERY = """
select coalesce(nullif(application_name, ''), '(none)'), coalesce(usename, '(none)'), count(*)
from pg_stat_activity
where backend_type = 'client backend' and pid <> pg_backend_pid()
group by 1, 2
order by 1, 2
"""

Group = tuple[str, str]
"""A kind of connection: application name and role."""


LATENCY_BUCKETS_MS = [
    0,
    50,
    100,
    150,
    200,
    250,
    300,
    400,
    500,
    750,
    1000,
    2000,
    5000,
    10000,
]
"""Lower edges of the latency histogram's buckets; the last one is open-ended.
Fixed, so that reports of different runs can be compared."""


@dataclass
class Results:
    requests: list[tuple[float, float, bool]] = field(default_factory=list)
    """Every request: when it started (seconds into the run), how long it
    took (seconds), and whether it got a 2xx."""
    statuses: Counter[str] = field(default_factory=Counter)
    errors: Counter[str] = field(default_factory=Counter)
    lock: threading.Lock = field(default_factory=threading.Lock)

    def add(
        self, started: float, latency: float, status: str | None, error: str | None
    ) -> None:
        with self.lock:
            self.requests.append(
                (started, latency, status is not None and status.startswith("2"))
            )
            if status is not None:
                self.statuses[status] += 1
            if error is not None:
                self.errors[error] += 1


def psql_url(database_url: str) -> str:
    """The URL psql understands: no SQLAlchemy driver in the scheme."""
    scheme, sep, rest = database_url.partition("://")
    return scheme.split("+")[0] + sep + rest


def api_role(database_url: str) -> str:
    """The role the API connects as. Supavisor's user names carry the project
    (`postgres.<ref>`); the role in the database is the part before the dot."""
    user = unquote(urlsplit(psql_url(database_url)).username or "postgres")
    return user.split(".")[0]


def sample_connections(database_url: str) -> Counter[Group]:
    out = subprocess.run(
        [
            "psql",
            psql_url(database_url),
            "-X",
            "-A",
            "-t",
            "-F",
            "\t",
            "-v",
            "ON_ERROR_STOP=1",
            "-c",
            CONNECTIONS_QUERY,
        ],
        check=True,
        capture_output=True,
        text=True,
        timeout=30,
    ).stdout
    counts: Counter[Group] = Counter()
    for line in out.splitlines():
        if line.strip():
            app, role, count = line.split("\t")
            counts[(app, role)] = int(count)
    return counts


def direct(counts: Counter[Group], role: str) -> int:
    """Connections of the API's role that don't come through the pooler."""
    return sum(n for (app, r), n in counts.items() if r == role and app != POOLER)


def pooled(counts: Counter[Group], role: str) -> int:
    """Connections the pooler holds for the API's role."""
    return sum(n for (app, r), n in counts.items() if r == role and app == POOLER)


def worker(
    host: str,
    port: int | None,
    https: bool,
    path: str,
    origin: float,
    deadline: float,
    results: Results,
) -> None:
    conn_class = http.client.HTTPSConnection if https else http.client.HTTPConnection

    def connect() -> http.client.HTTPConnection:
        return conn_class(host, port, timeout=30)

    conn = connect()
    while time.monotonic() < deadline:
        start = time.monotonic()
        try:
            conn.request("GET", path, headers={"User-Agent": "drawing-duel-load-test"})
            response = conn.getresponse()
            response.read()
            results.add(
                start - origin, time.monotonic() - start, str(response.status), None
            )
            if response.will_close:
                conn.close()
                conn = connect()
        except (OSError, http.client.HTTPException) as error:
            results.add(
                start - origin, time.monotonic() - start, None, type(error).__name__
            )
            conn.close()
            conn = connect()
    conn.close()


def percentile(sorted_values: list[float], p: float) -> float:
    if not sorted_values:
        return 0.0
    index = min(len(sorted_values) - 1, max(0, round(p / 100 * len(sorted_values)) - 1))
    return sorted_values[index]


def histogram(latencies_ms: list[float]) -> list[dict]:
    counts = [0] * len(LATENCY_BUCKETS_MS)
    for value in latencies_ms:
        index = max(i for i, edge in enumerate(LATENCY_BUCKETS_MS) if value >= edge)
        counts[index] += 1
    return [
        {
            "from_ms": edge,
            "to_ms": LATENCY_BUCKETS_MS[i + 1]
            if i + 1 < len(LATENCY_BUCKETS_MS)
            else None,
            "count": counts[i],
        }
        for i, edge in enumerate(LATENCY_BUCKETS_MS)
    ]


def timeline(requests: list[tuple[float, float, bool]], elapsed: float) -> list[dict]:
    """Requests finished in each second of the run, and how many failed."""
    seconds = max(1, round(elapsed))
    done = [0] * seconds
    failed = [0] * seconds
    for started, latency, ok in requests:
        second = min(seconds - 1, int(started + latency))
        done[second] += 1
        if not ok:
            failed[second] += 1
    return [
        {"second": s, "requests": done[s], "failed": failed[s]} for s in range(seconds)
    ]


def ms(value: float) -> str:
    return f"{value:.0f} ms"


def summary_markdown(r: dict) -> str:
    """The run as Markdown, for the job summary and the log."""
    req, lat, conn = r["requests"], r["requests"]["latency_ms"], r["connections"]
    role, pooler = r["api_role"], r["pooler_name"]
    samples = conn["samples"]
    groups = sorted(
        {(c["application"], c["role"]) for s in samples for c in s["counts"]}
    )

    def count(sample: dict, group: Group) -> int:
        return next(
            (
                c["count"]
                for c in sample["counts"]
                if (c["application"], c["role"]) == group
            ),
            0,
        )

    before, after = samples[0], samples[-1]
    later = samples[1:]
    lines = [
        "## Load test",
        "",
        f"`GET {r['target']['path']}`, {r['target']['concurrency']} concurrent requests for {r['target']['duration']:.0f} s.",
        "",
        "| Requests | Per second | Failed | p50 | p90 | p99 | Slowest |",
        "| --- | --- | --- | --- | --- | --- | --- |",
        (
            f"| {req['total']} | {req['per_second']:.1f} | {req['failed']} | {ms(lat['p50'])} | "
            f"{ms(lat['p90'])} | {ms(lat['p99'])} | {ms(lat['max'])} |"
        ),
        "",
        "**Responses:** "
        + ", ".join(
            [f"{k}: {v}" for k, v in sorted(req["statuses"].items())]
            + [f"{k}: {v}" for k, v in sorted(req["errors"].items())]
        ),
        "",
        "### Database connections",
        "",
        (
            f"Client connections in `pg_stat_activity`, {len(samples) - 2} samples during the run. "
            f"The API connects as `{role}`; through the pooler its connections show as `{pooler}`."
        ),
        "",
        "| Application | Role | Before | Peak during | After |",
        "| --- | --- | --- | --- | --- |",
        *[
            f"| `{app}` | `{rl}` | {count(before, (app, rl))} | {max(count(s, (app, rl)) for s in later)} | {count(after, (app, rl))} |"
            for app, rl in groups
        ],
        "",
        (
            f"**`{role}` connections not through `{pooler}`:** {conn['direct_before']} before, {conn['direct_peak']} at the peak "
            f"(allowed growth: {r['target']['max_growth']})."
        ),
    ]
    lines += [""] + [f"> [!WARNING]\n> {w}" for w in r["warnings"]]
    lines += [""] + ([f"> [!CAUTION]\n> {p}" for p in r["problems"]] or ["**Passed.**"])
    return "\n".join(lines) + "\n"


def main() -> int:
    api_url = os.environ["API_URL"].rstrip("/")
    if "://" not in api_url:
        api_url = f"https://{api_url}"
    database_url = os.environ["DATABASE_URL"]
    path = os.getenv("LOAD_PATH") or "/health"
    concurrency = int(os.getenv("CONCURRENCY") or "100")
    duration = float(os.getenv("DURATION") or "60")
    interval = float(os.getenv("SAMPLE_INTERVAL") or "5")
    max_growth = int(os.getenv("MAX_GROWTH") or "0")
    results_dir = Path(os.getenv("RESULTS_DIR") or ".")

    target = urlsplit(api_url)
    role = api_role(database_url)
    started_at = datetime.now(UTC)
    print(
        f"Load test: GET {path}, {concurrency} concurrent requests for {duration:.0f} s.",
        flush=True,
    )

    # Times are seconds since the load started: the "before" sample is
    # negative, the "after" one past the duration.
    before_taken = time.monotonic()
    before = sample_connections(database_url)
    load_started = time.monotonic()
    samples: list[tuple[str, float, Counter[Group]]] = [
        ("before", before_taken - load_started, before)
    ]
    sampler_errors: list[str] = []
    stop = threading.Event()

    def sampler() -> None:
        while not stop.wait(interval):
            try:
                samples.append(
                    (
                        "during",
                        time.monotonic() - load_started,
                        sample_connections(database_url),
                    )
                )
            except (subprocess.SubprocessError, OSError) as error:
                sampler_errors.append(str(error))

    results = Results()
    sampler_thread = threading.Thread(target=sampler, daemon=True)
    sampler_thread.start()
    deadline = load_started + duration
    workers = [
        threading.Thread(
            target=worker,
            args=(
                target.hostname,
                target.port,
                target.scheme == "https",
                path,
                load_started,
                deadline,
                results,
            ),
            daemon=True,
        )
        for _ in range(concurrency)
    ]
    for t in workers:
        t.start()
    for t in workers:
        t.join()
    elapsed = time.monotonic() - load_started
    stop.set()
    sampler_thread.join()
    samples.append(
        ("after", time.monotonic() - load_started, sample_connections(database_url))
    )

    latencies = sorted(latency * 1000 for _s, latency, _ok in results.requests)
    total = len(latencies)
    ok = sum(1 for *_x, good in results.requests if good)
    failed = total - ok
    counts_after_start = [c for phase, _t, c in samples if phase != "before"]
    direct_before = direct(samples[0][2], role)
    direct_peak = max(direct(c, role) for c in counts_after_start)
    pooler_peak = max(pooled(c, role) for c in counts_after_start)
    pooler_seen = any(app == POOLER for _p, _t, c in samples for (app, _r) in c)

    problems = []
    if total == 0:
        problems.append("No request was sent.")
    if failed:
        problems.append(f"{failed} of {total} requests didn't get a 2xx response.")
    if direct_peak - direct_before > max_growth:
        problems.append(
            f"`{role}` connections not through `{POOLER}` grew from {direct_before} to {direct_peak}: "
            "the API opens direct database connections."
        )
    warnings = []
    if not pooler_seen:
        warnings.append(
            f"No connection named `{POOLER}` was seen: the pooler may name its connections differently."
        )
    if sampler_errors:
        warnings.append(
            f"{len(sampler_errors)} connection samples failed: {sampler_errors[0]}"
        )

    run_url = None
    if os.getenv("GITHUB_RUN_ID"):
        run_url = f"{os.getenv('GITHUB_SERVER_URL', 'https://github.com')}/{os.getenv('GITHUB_REPOSITORY')}/actions/runs/{os.getenv('GITHUB_RUN_ID')}"
    report = {
        "version": 1,
        "started_at": started_at.isoformat(timespec="seconds"),
        "trigger": os.getenv("GITHUB_EVENT_NAME") or "local",
        "run_url": run_url,
        "commit": os.getenv("GITHUB_SHA"),
        "target": {
            "host": target.hostname,
            "path": path,
            "concurrency": concurrency,
            "duration": duration,
            "max_growth": max_growth,
        },
        "api_role": role,
        "pooler_name": POOLER,
        "requests": {
            "total": total,
            "ok": ok,
            "failed": failed,
            "elapsed": round(elapsed, 3),
            "per_second": round(total / elapsed, 2) if elapsed else 0.0,
            "latency_ms": {
                "min": round(latencies[0], 1) if latencies else 0.0,
                "mean": round(sum(latencies) / total, 1) if total else 0.0,
                "p50": round(percentile(latencies, 50), 1),
                "p90": round(percentile(latencies, 90), 1),
                "p99": round(percentile(latencies, 99), 1),
                "max": round(latencies[-1], 1) if latencies else 0.0,
            },
            "statuses": dict(sorted(results.statuses.items())),
            "errors": dict(sorted(results.errors.items())),
            "histogram": histogram(latencies),
            "timeline": timeline(results.requests, elapsed),
        },
        "connections": {
            "samples": [
                {
                    "phase": phase,
                    "at": round(at, 1),
                    "counts": [
                        {"application": app, "role": r, "count": n}
                        for (app, r), n in sorted(c.items())
                    ],
                }
                for phase, at, c in sorted(samples, key=lambda s: s[1])
            ],
            "direct_before": direct_before,
            "direct_peak": direct_peak,
            "pooler_peak": pooler_peak,
        },
        "passed": not problems,
        "problems": problems,
        "warnings": warnings,
    }

    results_dir.mkdir(parents=True, exist_ok=True)
    (results_dir / "results.json").write_text(
        json.dumps(report, indent=2) + "\n", encoding="utf-8"
    )
    markdown = summary_markdown(report)
    print(markdown)
    if summary := os.getenv("GITHUB_STEP_SUMMARY"):
        with open(summary, "a", encoding="utf-8") as f:
            f.write(markdown)
    for w in warnings:
        print(f"::warning::{w}")
    for p in problems:
        print(f"::error::{p}")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
