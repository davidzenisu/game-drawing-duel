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
Supabase limits. Writes a report to $GITHUB_STEP_SUMMARY when it's set.

Uses only the standard library and psql, so it runs on a bare runner.
"""

from __future__ import annotations

import http.client
import os
import subprocess
import sys
import threading
import time
from collections import Counter
from dataclasses import dataclass, field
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


@dataclass
class Results:
    latencies: list[float] = field(default_factory=list)
    statuses: Counter[str] = field(default_factory=Counter)
    errors: Counter[str] = field(default_factory=Counter)
    lock: threading.Lock = field(default_factory=threading.Lock)

    def add(self, latency: float, status: str | None, error: str | None) -> None:
        with self.lock:
            self.latencies.append(latency)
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


def worker(
    host: str,
    port: int | None,
    https: bool,
    path: str,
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
            results.add(time.monotonic() - start, str(response.status), None)
            if response.will_close:
                conn.close()
                conn = connect()
        except (OSError, http.client.HTTPException) as error:
            results.add(time.monotonic() - start, None, type(error).__name__)
            conn.close()
            conn = connect()
    conn.close()


def percentile(sorted_values: list[float], p: float) -> float:
    if not sorted_values:
        return 0.0
    index = min(len(sorted_values) - 1, max(0, round(p / 100 * len(sorted_values)) - 1))
    return sorted_values[index]


def ms(seconds: float) -> str:
    return f"{seconds * 1000:.0f} ms"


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

    target = urlsplit(api_url)
    role = api_role(database_url)
    print(
        f"Load test: GET {path}, {concurrency} concurrent requests for {duration:.0f} s.",
        flush=True,
    )

    before = sample_connections(database_url)
    during: list[Counter[Group]] = []
    sampler_errors: list[str] = []
    stop = threading.Event()

    def sampler() -> None:
        while not stop.wait(interval):
            try:
                during.append(sample_connections(database_url))
            except (subprocess.SubprocessError, OSError) as error:
                sampler_errors.append(str(error))

    results = Results()
    sampler_thread = threading.Thread(target=sampler, daemon=True)
    sampler_thread.start()
    started = time.monotonic()
    deadline = started + duration
    workers = [
        threading.Thread(
            target=worker,
            args=(
                target.hostname,
                target.port,
                target.scheme == "https",
                path,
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
    elapsed = time.monotonic() - started
    stop.set()
    sampler_thread.join()
    after = sample_connections(database_url)

    # Report.
    latencies = sorted(results.latencies)
    total = len(latencies)
    ok = sum(n for status, n in results.statuses.items() if status.startswith("2"))
    failed = total - ok
    samples = [before, *during, after]
    groups = sorted(set().union(*samples))
    peak = Counter({g: max(s[g] for s in [*during, after]) for g in groups})
    direct_before = direct(before, role)
    direct_peak = max(direct(s, role) for s in [*during, after])
    pooler_seen = any(app == POOLER for s in samples for (app, _r) in s)

    lines = [
        "## Load test",
        "",
        f"`GET {path}`, {concurrency} concurrent requests for {duration:.0f} s.",
        "",
        "| Requests | Per second | Failed | p50 | p90 | p99 | Slowest |",
        "| --- | --- | --- | --- | --- | --- | --- |",
        (
            f"| {total} | {total / elapsed:.1f} | {failed} | {ms(percentile(latencies, 50))} | "
            f"{ms(percentile(latencies, 90))} | {ms(percentile(latencies, 99))} | {ms(latencies[-1] if latencies else 0)} |"
        ),
        "",
        "**Responses:** "
        + ", ".join(
            [f"{status}: {n}" for status, n in sorted(results.statuses.items())]
            + [f"{error}: {n}" for error, n in sorted(results.errors.items())]
        ),
        "",
        "### Database connections",
        "",
        (
            f"Client connections in `pg_stat_activity`, {len(during)} samples during the run. "
            f"The API connects as `{role}`; through the pooler its connections show as `{POOLER}`."
        ),
        "",
        "| Application | Role | Before | Peak during | After |",
        "| --- | --- | --- | --- | --- |",
        *[
            f"| `{app}` | `{r}` | {before[(app, r)]} | {peak[(app, r)]} | {after[(app, r)]} |"
            for app, r in groups
        ],
        "",
        (
            f"**`{role}` connections not through `{POOLER}`:** {direct_before} before, {direct_peak} at the peak "
            f"(allowed growth: {max_growth})."
        ),
    ]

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

    lines += [""] + [f"> [!WARNING]\n> {w}" for w in warnings]
    lines += [""] + ([f"> [!CAUTION]\n> {p}" for p in problems] or ["**Passed.**"])
    report = "\n".join(lines) + "\n"
    print(report)
    if summary := os.getenv("GITHUB_STEP_SUMMARY"):
        with open(summary, "a", encoding="utf-8") as f:
            f.write(report)
    for w in warnings:
        print(f"::warning::{w}")
    for p in problems:
        print(f"::error::{p}")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
