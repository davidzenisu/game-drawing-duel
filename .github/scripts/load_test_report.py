#!/usr/bin/env python3
"""Renders a load test's results.json (see load_test.py) as a self-contained
HTML report: the outcome, the key numbers, requests per second and the latency
distribution, and the database connections over the run.

Usage: load_test_report.py RESULTS_JSON REPORT_HTML

Uses only the standard library; the charts are inline SVG, with a tooltip on
every bar and every second (or sample) of the lines.
"""

from __future__ import annotations

import json
import math
import re
import sys
from datetime import datetime
from html import escape
from pathlib import Path

WIDTH = 720
HEIGHT = 240
TOP, BOTTOM, LEFT = 14, 40, 62


def nice_ticks(maximum: float, count: int = 5) -> list[float]:
    """Round tick values from 0 to at least `maximum`."""
    if maximum <= 0:
        return [0, 1]
    raw = maximum / count
    magnitude = 10 ** math.floor(math.log10(raw))
    step = next(m * magnitude for m in (1, 2, 2.5, 5, 10) if m * magnitude >= raw)
    ticks = [0.0]
    while ticks[-1] < maximum:
        ticks.append(round(ticks[-1] + step, 10))
    return ticks


def fmt(value: float) -> str:
    return f"{value:,.0f}" if value >= 10 or value == int(value) else f"{value:,.1f}"


def ms(value: float) -> str:
    return f"{value / 1000:,.2f} s" if value >= 1000 else f"{value:,.0f} ms"


def y_axis(ticks: list[float], scale_y, plot_right: float, label: str) -> str:
    parts = []
    for t in ticks:
        y = scale_y(t)
        parts.append(
            f'<line class="grid" x1="{LEFT}" x2="{plot_right}" y1="{y:.1f}" y2="{y:.1f}"/>'
        )
        parts.append(
            f'<text class="tick" x="{LEFT - 8}" y="{y + 4:.1f}" text-anchor="end">{fmt(t)}</text>'
        )
    parts.append(
        f'<text class="axis-label" transform="translate(12 {TOP + (HEIGHT - TOP - BOTTOM) / 2}) rotate(-90)" '
        f'text-anchor="middle">{escape(label)}</text>'
    )
    return "".join(parts)


def line_chart(
    title: str,
    series: list[dict],
    xs: list[float],
    x_label: str,
    y_label: str,
    x_ticks: list[float],
    tooltip,
    markers: list[tuple[float, str]] = (),
    step: bool = False,
    right: int = 16,
) -> str:
    """Lines over a shared x. Each series: name, css class, values (one per
    x). `tooltip(i)` gives the text for the i-th x. Series get a direct label
    at their end when `right` leaves room for it."""
    plot_right = WIDTH - right
    x_min, x_max = min(xs + list(x_ticks)), max(xs + list(x_ticks))
    y_max = max([v for s in series for v in s["values"]] + [1])
    ticks = nice_ticks(y_max)

    def sx(x: float) -> float:
        return LEFT + (x - x_min) / ((x_max - x_min) or 1) * (plot_right - LEFT)

    def sy(y: float) -> float:
        return HEIGHT - BOTTOM - y / ticks[-1] * (HEIGHT - TOP - BOTTOM)

    parts = [y_axis(ticks, sy, plot_right, y_label)]
    for t in x_ticks:
        parts.append(
            f'<text class="tick" x="{sx(t):.1f}" y="{HEIGHT - BOTTOM + 18}" text-anchor="middle">{fmt(t)}</text>'
        )
    parts.append(
        f'<text class="axis-label" x="{(LEFT + plot_right) / 2}" y="{HEIGHT - 4}" text-anchor="middle">{escape(x_label)}</text>'
    )
    parts.append(
        f'<line class="baseline" x1="{LEFT}" x2="{plot_right}" y1="{sy(0):.1f}" y2="{sy(0):.1f}"/>'
    )
    for x, label in markers:
        parts.append(
            f'<line class="marker" x1="{sx(x):.1f}" x2="{sx(x):.1f}" y1="{TOP}" y2="{HEIGHT - BOTTOM}"/>'
        )
        parts.append(
            f'<text class="tick" x="{sx(x) + 4:.1f}" y="{TOP + 10}">{escape(label)}</text>'
        )

    label_ys: list[float] = []
    for s in series:
        points = []
        for i, (x, v) in enumerate(zip(xs, s["values"], strict=True)):
            if step and i:
                points.append(f"{sx(x):.1f},{sy(s['values'][i - 1]):.1f}")
            points.append(f"{sx(x):.1f},{sy(v):.1f}")
        parts.append(f'<polyline class="line {s["css"]}" points="{" ".join(points)}"/>')
        if len(xs) <= 40:
            for x, v in zip(xs, s["values"], strict=True):
                parts.append(
                    f'<circle class="dot {s["css"]}" cx="{sx(x):.1f}" cy="{sy(v):.1f}" r="4"/>'
                )
        if right > 16:
            y = sy(s["values"][-1]) + 4
            while any(abs(y - other) < 14 for other in label_ys):
                y -= 14
            label_ys.append(y)
            parts.append(
                f'<text class="direct-label" x="{plot_right + 8}" y="{y:.1f}">{escape(s["name"])}</text>'
            )

    # Hover: a band per x with a guide line and a tooltip.
    for i, x in enumerate(xs):
        left = (sx(xs[i - 1]) + sx(x)) / 2 if i else sx(x) - 4
        rgt = (sx(x) + sx(xs[i + 1])) / 2 if i + 1 < len(xs) else sx(x) + 4
        parts.append(
            f'<g class="hit"><rect x="{left:.1f}" y="{TOP}" width="{max(rgt - left, 1):.1f}" height="{HEIGHT - TOP - BOTTOM}"/>'
            f'<line class="guide" x1="{sx(x):.1f}" x2="{sx(x):.1f}" y1="{TOP}" y2="{HEIGHT - BOTTOM}"/>'
            f"<title>{escape(tooltip(i))}</title></g>"
        )

    legend = ""
    if len(series) > 1:
        legend = (
            '<div class="legend">'
            + "".join(
                f'<span><i class="swatch {s["css"]}"></i>{escape(s["name"])}</span>'
                for s in series
            )
            + "</div>"
        )
    return (
        f"<figure><figcaption>{escape(title)}</figcaption>{legend}"
        f'<svg viewBox="0 0 {WIDTH} {HEIGHT}" role="img" aria-label="{escape(title)}">{"".join(parts)}</svg></figure>'
    )


def bar_chart(
    title: str,
    labels: list[str],
    values: list[int],
    x_label: str,
    y_label: str,
    tooltip,
) -> str:
    plot_right = WIDTH - 16
    ticks = nice_ticks(max(values + [1]))
    slot = (plot_right - LEFT) / len(values)
    bar = max(slot - 2, 1)  # 2px gap between bars

    def sy(y: float) -> float:
        return HEIGHT - BOTTOM - y / ticks[-1] * (HEIGHT - TOP - BOTTOM)

    parts = [y_axis(ticks, sy, plot_right, y_label)]
    base = sy(0)
    for i, (label, v) in enumerate(zip(labels, values, strict=True)):
        x = LEFT + i * slot + 1
        if v:
            # A bar with a few requests still shows: at least 2px tall.
            top = min(sy(v), base - 2)
            r = min(4, bar / 2, base - top)
            parts.append(
                f'<path class="bar" d="M{x:.1f},{base:.1f} V{top + r:.1f} Q{x:.1f},{top:.1f} {x + r:.1f},{top:.1f} '
                f'H{x + bar - r:.1f} Q{x + bar:.1f},{top:.1f} {x + bar:.1f},{top + r:.1f} V{base:.1f} Z"/>'
            )
        parts.append(
            f'<text class="tick" x="{x + bar / 2:.1f}" y="{HEIGHT - BOTTOM + 16}" text-anchor="middle">{escape(label)}</text>'
        )
        parts.append(
            f'<g class="hit"><rect x="{x - 1:.1f}" y="{TOP}" width="{slot:.1f}" height="{HEIGHT - TOP - BOTTOM}"/>'
            f"<title>{escape(tooltip(i))}</title></g>"
        )
    parts.append(
        f'<line class="baseline" x1="{LEFT}" x2="{plot_right}" y1="{base:.1f}" y2="{base:.1f}"/>'
    )
    parts.append(
        f'<text class="axis-label" x="{(LEFT + plot_right) / 2}" y="{HEIGHT - 4}" text-anchor="middle">{escape(x_label)}</text>'
    )
    return (
        f"<figure><figcaption>{escape(title)}</figcaption>"
        f'<svg viewBox="0 0 {WIDTH} {HEIGHT}" role="img" aria-label="{escape(title)}">{"".join(parts)}</svg></figure>'
    )


def inline(text: str) -> str:
    """Escapes text, turning its `code` spans (as in the job summary) into <code>."""
    return re.sub(r"`([^`]+)`", r"<code>\1</code>", escape(text))


def table(headers: list[str], rows: list[list[str]], numeric_from: int = 1) -> str:
    head = "".join(
        f"<th{' class=num' if i >= numeric_from else ''}>{escape(h)}</th>"
        for i, h in enumerate(headers)
    )
    body = "".join(
        "<tr>"
        + "".join(
            f"<td{' class=num' if i >= numeric_from else ''}>{c}</td>"
            for i, c in enumerate(row)
        )
        + "</tr>"
        for row in rows
    )
    return f"<table><thead><tr>{head}</tr></thead><tbody>{body}</tbody></table>"


def render(r: dict) -> str:
    req, lat, conn, target = (
        r["requests"],
        r["requests"]["latency_ms"],
        r["connections"],
        r["target"],
    )
    role, pooler = r["api_role"], r["pooler_name"]
    samples = conn["samples"]
    started = datetime.fromisoformat(r["started_at"])
    passed = r["passed"]

    # Requests per second.
    timeline = req["timeline"]
    seconds = [t["second"] + 1 for t in timeline]
    rps_series = [
        {"name": "Requests", "css": "s1", "values": [t["requests"] for t in timeline]}
    ]
    if req["failed"]:
        rps_series.append(
            {
                "name": "Failed",
                "css": "critical",
                "values": [t["failed"] for t in timeline],
            }
        )
    rps_chart = line_chart(
        "Requests finished per second",
        rps_series,
        seconds,
        "Seconds into the run",
        "Requests",
        [t for t in nice_ticks(max(seconds)) if t <= max(seconds)],
        lambda i: (
            f"Second {seconds[i]}: {timeline[i]['requests']:,} requests"
            + (f", {timeline[i]['failed']:,} failed" if req["failed"] else "")
        ),
    )

    # Latency distribution.
    buckets = req["histogram"]
    while len(buckets) > 1 and buckets[-1]["count"] == 0:
        buckets = buckets[:-1]

    def bucket_label(b: dict) -> str:
        return f"≥{ms(b['from_ms'])}" if b["to_ms"] is None else ms(b["from_ms"])

    histogram_chart = bar_chart(
        "Latency distribution",
        [bucket_label(b) for b in buckets],
        [b["count"] for b in buckets],
        "Response time (bucket lower edge)",
        "Requests",
        lambda i: (
            f"{ms(buckets[i]['from_ms'])} or more: {buckets[i]['count']:,} requests"
            if buckets[i]["to_ms"] is None
            else f"{ms(buckets[i]['from_ms'])} – {ms(buckets[i]['to_ms'])}: {buckets[i]['count']:,} requests"
        ),
    )

    # Connections over time.
    def total(sample: dict, test) -> int:
        return sum(c["count"] for c in sample["counts"] if test(c))

    def is_pooled(c: dict) -> bool:
        return c["role"] == role and c["application"] == pooler

    def is_direct(c: dict) -> bool:
        return c["role"] == role and c["application"] != pooler

    groups = [
        ("API through the pooler", "s1", is_pooled),
        ("API direct", "s2", is_direct),
        ("Other (Supabase's own)", "s3", lambda c: c["role"] != role),
    ]
    at = [s["at"] for s in samples]
    conn_series = [
        {"name": n, "css": css, "values": [total(s, test) for s in samples]}
        for n, css, test in groups
    ]
    conn_chart = line_chart(
        "Database connections",
        conn_series,
        at,
        "Seconds since the load started",
        "Connections",
        [t for t in nice_ticks(max(at)) if t <= max(at) + 1],
        lambda i: (
            f"{samples[i]['phase'].capitalize()} ({at[i]:+.0f} s): "
            + ", ".join(f"{s['name']} {s['values'][i]}" for s in conn_series)
        ),
        markers=[(0, "load starts"), (target["duration"], "load ends")],
        step=True,
        right=170,
    )

    # Connections per application and role.
    keys = sorted({(c["application"], c["role"]) for s in samples for c in s["counts"]})

    def count(sample: dict, key: tuple[str, str]) -> int:
        return next(
            (
                c["count"]
                for c in sample["counts"]
                if (c["application"], c["role"]) == key
            ),
            0,
        )

    conn_rows = [
        [
            f"<code>{escape(app)}</code>",
            f"<code>{escape(rl)}</code>",
            str(count(samples[0], (app, rl))),
            str(max(count(s, (app, rl)) for s in samples[1:])),
            str(count(samples[-1], (app, rl))),
        ]
        for app, rl in keys
    ]

    tiles = [
        ("Requests", f"{req['total']:,}", f"{req['per_second']:,.1f} per second"),
        ("Failed", f"{req['failed']:,}", "not a 2xx response"),
        ("p50", ms(lat["p50"]), f"p90 {ms(lat['p90'])}"),
        ("p99", ms(lat["p99"]), f"slowest {ms(lat['max'])}"),
        (
            "Pooler peak",
            str(conn["pooler_peak"]),
            f"<code>{escape(pooler)}</code> connections of <code>{escape(role)}</code>",
        ),
        (
            "Direct connections",
            f"{conn['direct_before']} → {conn['direct_peak']}",
            f"allowed growth {target['max_growth']}",
        ),
    ]
    responses = [
        [f"<code>{escape(k)}</code>", f"{v:,}"] for k, v in req["statuses"].items()
    ] + [[escape(k), f"{v:,}"] for k, v in req["errors"].items()]
    callouts = "".join(
        f'<p class="callout critical-box">✕ {inline(p)}</p>' for p in r["problems"]
    ) + "".join(
        f'<p class="callout warning-box">⚠ {inline(w)}</p>' for w in r["warnings"]
    )
    run_link = (
        f' · <a href="{escape(r["run_url"])}">workflow run</a>'
        if r.get("run_url")
        else ""
    )
    commit = (
        f" · commit <code>{escape(r['commit'][:7])}</code>" if r.get("commit") else ""
    )

    return f"""<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Load test {started:%Y-%m-%d %H:%M} UTC: {"passed" if passed else "failed"}</title>
<style>
.viz-root {{
  color-scheme: light;
  --surface-0: #f6f6f4; --surface-1: #ffffff; --border: #e3e3e0;
  --text-primary: #191919; --text-secondary: #666666; --grid: #ececea;
  --series-1: #257de0; --series-2: #f47230; --series-3: #00b894;
  --good: #0aac23; --good-text: #006c10; --warning: #fbb315; --critical: #dc3c3d;
}}
@media (prefers-color-scheme: dark) {{
  .viz-root {{
    color-scheme: dark;
    --surface-0: #111111; --surface-1: #191919; --border: #2e2e2e;
    --text-primary: #efefef; --text-secondary: #9c9c9c; --grid: #2a2a2a;
    --series-1: #338ced; --series-2: #e76624; --series-3: #00a888;
    --good: #0aac23; --good-text: #0aac23; --warning: #fbb315; --critical: #dc3c3d;
  }}
}}
* {{ box-sizing: border-box; }}
body {{ margin: 0; }}
.viz-root {{ background: var(--surface-0); color: var(--text-primary); min-height: 100vh;
  font: 14px/1.45 system-ui, -apple-system, "Segoe UI", sans-serif; padding: 32px 16px; }}
main {{ max-width: 800px; margin: 0 auto; }}
h1 {{ font-size: 24px; margin: 0 0 4px; display: flex; align-items: center; gap: 12px; flex-wrap: wrap; }}
h2 {{ font-size: 16px; margin: 32px 0 12px; }}
.sub {{ color: var(--text-secondary); margin: 0 0 20px; }}
a {{ color: var(--series-1); }}
code {{ font: 12px ui-monospace, SFMono-Regular, Menlo, monospace; }}
.badge {{ font-size: 13px; font-weight: 600; padding: 3px 10px; border-radius: 999px; border: 1.5px solid; }}
.badge.good {{ color: var(--good-text); border-color: var(--good); }}
.badge.critical {{ color: var(--critical); border-color: var(--critical); }}
.callout {{ margin: 8px 0; padding: 10px 14px; border-radius: 8px; background: var(--surface-1); border-left: 4px solid; }}
.critical-box {{ border-color: var(--critical); }}
.warning-box {{ border-color: var(--warning); }}
.tiles {{ display: grid; grid-template-columns: repeat(auto-fit, minmax(170px, 1fr)); gap: 12px; }}
.tile {{ background: var(--surface-1); border: 1px solid var(--border); border-radius: 10px; padding: 12px 14px; }}
.tile .label {{ color: var(--text-secondary); font-size: 12px; }}
.tile .value {{ font-size: 26px; font-weight: 600; font-variant-numeric: tabular-nums; }}
.tile .note {{ color: var(--text-secondary); font-size: 12px; }}
figure {{ margin: 0 0 16px; background: var(--surface-1); border: 1px solid var(--border); border-radius: 10px; padding: 14px 14px 6px; }}
figcaption {{ font-weight: 600; margin-bottom: 6px; }}
svg {{ width: 100%; height: auto; display: block; overflow: visible; }}
.grid {{ stroke: var(--grid); stroke-width: 1; }}
.baseline {{ stroke: var(--text-secondary); stroke-width: 1; }}
.marker {{ stroke: var(--text-secondary); stroke-width: 1; stroke-dasharray: 3 3; }}
.tick {{ fill: var(--text-secondary); font-size: 11px; font-variant-numeric: tabular-nums; }}
.axis-label {{ fill: var(--text-secondary); font-size: 11px; }}
.direct-label {{ fill: var(--text-primary); font-size: 12px; }}
.line {{ fill: none; stroke-width: 2; stroke-linejoin: round; }}
.dot {{ stroke: var(--surface-1); stroke-width: 2; }}
.line.s1 {{ stroke: var(--series-1); }} .dot.s1, .swatch.s1 {{ fill: var(--series-1); background: var(--series-1); }}
.line.s2 {{ stroke: var(--series-2); }} .dot.s2, .swatch.s2 {{ fill: var(--series-2); background: var(--series-2); }}
.line.s3 {{ stroke: var(--series-3); }} .dot.s3, .swatch.s3 {{ fill: var(--series-3); background: var(--series-3); }}
.line.critical {{ stroke: var(--critical); }} .dot.critical, .swatch.critical {{ fill: var(--critical); background: var(--critical); }}
.bar {{ fill: var(--series-1); }}
.hit rect {{ fill: transparent; }}
.hit .guide {{ stroke: var(--text-secondary); stroke-width: 1; opacity: 0; }}
.hit:hover .guide {{ opacity: .6; }}
.hit:hover rect {{ fill: var(--text-secondary); fill-opacity: .06; }}
.legend {{ display: flex; gap: 16px; flex-wrap: wrap; color: var(--text-secondary); font-size: 12px; margin-bottom: 4px; }}
.swatch {{ display: inline-block; width: 10px; height: 10px; border-radius: 3px; margin-right: 6px; vertical-align: -1px; }}
table {{ width: 100%; border-collapse: collapse; background: var(--surface-1); border: 1px solid var(--border); border-radius: 10px; overflow: hidden; margin-bottom: 16px; }}
th, td {{ text-align: left; padding: 7px 12px; border-bottom: 1px solid var(--border); }}
th {{ color: var(--text-secondary); font-weight: 500; font-size: 12px; }}
tr:last-child td {{ border-bottom: 0; }}
.num {{ text-align: right; font-variant-numeric: tabular-nums; }}
.two {{ display: grid; align-items: start; grid-template-columns: repeat(auto-fit, minmax(300px, 1fr)); gap: 16px; }}
footer {{ color: var(--text-secondary); font-size: 12px; margin-top: 24px; }}
</style>
</head>
<body>
<div class="viz-root">
<main>
<h1>Load test <span class="badge {"good" if passed else "critical"}">{"✓ Passed" if passed else "✕ Failed"}</span></h1>
<p class="sub">{started:%A %d %B %Y, %H:%M} UTC · {escape(r["trigger"])} run · <code>GET {escape(target["host"] or "")}{escape(target["path"])}</code>,
{target["concurrency"]} concurrent requests for {target["duration"]:.0f} s{commit}{run_link}</p>
{callouts}
<div class="tiles">
{"".join(f'<div class="tile"><div class="label">{label}</div><div class="value">{value}</div><div class="note">{note}</div></div>' for label, value, note in tiles)}
</div>

<h2>Requests</h2>
{rps_chart}
{histogram_chart}
<div class="two">
{table(["Response time", "Value"], [[k, ms(lat[k])] for k in ("min", "mean", "p50", "p90", "p99", "max")])}
{table(["Response", "Requests"], responses)}
</div>

<h2>Database connections</h2>
<p class="sub">Client connections in <code>pg_stat_activity</code>, counted before the load, every few seconds during it, and after.
The API connects as <code>{escape(role)}</code>; through the pooler its connections show as <code>{escape(pooler)}</code>.
Any other <code>{escape(role)}</code> connection is direct, the kind Supabase limits.</p>
{conn_chart}
{table(["Application", "Role", "Before", "Peak during", "After"], conn_rows, numeric_from=2)}

<footer>Generated by <code>.github/scripts/load_test_report.py</code> from the run's <code>results.json</code>.</footer>
</main>
</div>
</body>
</html>
"""


def main() -> int:
    if len(sys.argv) != 3:
        print(__doc__)
        return 2
    results = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
    Path(sys.argv[2]).write_text(render(results), encoding="utf-8")
    print(f"Wrote {sys.argv[2]}.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
