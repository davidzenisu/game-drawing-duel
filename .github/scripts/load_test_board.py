#!/usr/bin/env python3
"""Adds a load test's results (results.json, see load_test.py) as a row at
the top of the results board: the table in the body of the open issue titled
"Load test results". Creates that issue when there's none.

Usage: load_test_board.py RESULTS_JSON

Needs $GITHUB_TOKEN (with issues: write) and $GITHUB_REPOSITORY; uses only
the standard library.
"""

from __future__ import annotations

import json
import os
import sys
import urllib.request
from datetime import datetime
from pathlib import Path

TITLE = "Load test results"
LABELS = ["testing", "performance"]
START = "<!-- load-test-results:start -->"
END = "<!-- load-test-results:end -->"
HEADER = (
    "| Date (UTC) | Trigger | Load | Req/s | p50 | p99 | Slowest | Failed | Pooler peak | Direct | Result | Run |\n"
    "| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | --- | --- | --- |"
)
INTRO = (
    "Results of the load test (`.github/workflows/load-test.yml`), newest first. "
    "The workflow adds a row after every run, scheduled or started by hand; each run's full "
    "report is in its `load-test-report` artifact (kept 90 days).\n\n"
    "- **Load:** concurrent requests × seconds, against `GET /health` unless noted.\n"
    "- **Pooler peak:** the most database connections the pooler (Supavisor) held for the API.\n"
    "- **Direct:** the API's connections not through the pooler, before → at the peak. "
    "They should never grow.\n"
)
MAX_BODY = 60_000
"""GitHub caps an issue body at 65,536 characters; the oldest rows go first."""


def api(method: str, path: str, body: dict | None = None) -> object:
    base = os.getenv("GITHUB_API_URL", "https://api.github.com")
    request = urllib.request.Request(
        f"{base}{path}",
        method=method,
        data=json.dumps(body).encode() if body is not None else None,
        headers={
            "Authorization": f"Bearer {os.environ['GITHUB_TOKEN']}",
            "Accept": "application/vnd.github+json",
            "X-GitHub-Api-Version": "2022-11-28",
            "Content-Type": "application/json",
        },
    )
    with urllib.request.urlopen(request, timeout=30) as response:
        return json.loads(response.read() or b"null")


def ms(value: float) -> str:
    return f"{value / 1000:.2f} s" if value >= 1000 else f"{value:.0f} ms"


def row(r: dict) -> str:
    req, lat, conn, target = (
        r["requests"],
        r["requests"]["latency_ms"],
        r["connections"],
        r["target"],
    )
    started = datetime.fromisoformat(r["started_at"])
    load = f"{target['concurrency']} × {target['duration']:.0f} s"
    if target["path"] != "/health":
        load += f" `{target['path']}`"
    trigger = {"schedule": "weekly", "workflow_dispatch": "manual"}.get(
        r["trigger"], r["trigger"]
    )
    result = "✅ Passed" if r["passed"] else "❌ Failed"
    run = f"[run]({r['run_url']})" if r.get("run_url") else ""
    cells = [
        f"{started:%Y-%m-%d %H:%M}",
        trigger,
        load,
        f"{req['per_second']:.1f}",
        ms(lat["p50"]),
        ms(lat["p99"]),
        ms(lat["max"]),
        f"{req['failed']:,}",
        str(conn["pooler_peak"]),
        f"{conn['direct_before']} → {conn['direct_peak']}",
        result,
        run,
    ]
    return "| " + " | ".join(cells) + " |"


def add_row(body: str, new_row: str) -> str:
    """The issue body with `new_row` at the top of its table. A body without
    the table (a new issue, or the markers edited away) gets a fresh one."""
    if START in body and END in body and body.index(START) < body.index(END):
        before, rest = body.split(START, 1)
        table, after = rest.split(END, 1)
        rows = [line for line in table.strip().splitlines()[2:] if line.startswith("|")]
    else:
        before, after, rows = (
            (body.rstrip() + "\n\n" if body.strip() else INTRO + "\n"),
            "\n",
            [],
        )
    rows.insert(0, new_row)

    def build() -> str:
        return f"{before}{START}\n{HEADER}\n" + "\n".join(rows) + f"\n{END}{after}"

    while len(build()) > MAX_BODY and len(rows) > 1:
        rows.pop()
    return build()


def find_issue(repo: str) -> dict | None:
    for page in range(1, 11):
        issues = api("GET", f"/repos/{repo}/issues?state=open&per_page=100&page={page}")
        for issue in issues:
            if issue["title"] == TITLE and "pull_request" not in issue:
                return issue
        if len(issues) < 100:
            return None
    return None


def main() -> int:
    if len(sys.argv) != 2:
        print(__doc__)
        return 2
    results = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
    repo = os.environ["GITHUB_REPOSITORY"]
    new_row = row(results)
    issue = find_issue(repo)
    if issue is None:
        issue = api(
            "POST",
            f"/repos/{repo}/issues",
            {"title": TITLE, "body": add_row("", new_row), "labels": LABELS},
        )
        print(f"Created the results board: {issue['html_url']}")
    else:
        api(
            "PATCH",
            f"/repos/{repo}/issues/{issue['number']}",
            {"body": add_row(issue.get("body") or "", new_row)},
        )
        print(f"Added the run to the results board: {issue['html_url']}")
    if summary := os.getenv("GITHUB_STEP_SUMMARY"):
        with open(summary, "a", encoding="utf-8") as f:
            f.write(f"\nResults board: {issue['html_url']}\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
