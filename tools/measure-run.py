#!/usr/bin/env python3
"""Measures the run of a year or month: tokens, time per photo and video, and what it would cost through the API.

    python3 tools/measure-run.py 2020
    python3 tools/measure-run.py 2021-03

Reads the file times of the scan and the logs of its filter sessions, and writes
data/<year>/metrics.json, or metrics-03.json for a month. A year includes the sessions of its months.
Scan times are measured for a whole year only, and only while its previews exist. The filter runs on the Claude subscription, so the dollar figure is what
the same tokens would cost at API prices, not a bill.
"""
import json
import re
import sys
from datetime import datetime
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LOGS = Path.home() / ".claude/projects" / re.sub(r"[^A-Za-z0-9]", "-", str(ROOT))
# claude-opus-5-6, dollars per million tokens, checked 2026-12-27.
PRICES = {"input": 4.0, "cache_write_5m": 5.0, "cache_write_1h": 8.0, "cache_read": 0.20, "output": 20.0}
MODEL = "claude-opus-5-6"
SCAN_BIN = 25


def split(rows):
    """Least squares for value = photos * a + videos * b; rows are (photos, videos, value)."""
    pp = sum(p * p for p, _, _ in rows); vv = sum(v * v for _, v, _ in rows); pv = sum(p * v for p, v, _ in rows)
    py = sum(p * y for p, _, y in rows); vy = sum(v * y for _, v, y in rows)
    det = pp * vv - pv * pv
    if not det:
        return {"photo": None, "video": None}
    return {"photo": round((py * vv - vy * pv) / det, 4), "video": round((vy * pp - py * pv) / det, 4)}


def scan_metrics(year_dir, items):
    kind = {i["id"]: i["kind"] for i in items}
    done = sorted((f.stat().st_birthtime, kind.get(int(f.stem))) for f in (year_dir / "previews").glob("*.jpg"))
    if not done:
        return None
    start, end = (year_dir / "numbers.json").stat().st_mtime, (year_dir / "scan.json").stat().st_mtime
    rows, before = [], start
    for at in range(0, len(done), SCAN_BIN):
        part = done[at:at + SCAN_BIN]
        videos = sum(k == "video" for _, k in part)
        rows.append((len(part) - videos, videos, part[-1][0] - before))
        before = part[-1][0]
    return {"total_seconds": round(end - start), "previews_seconds": round(done[-1][0] - start),
            "comparing_seconds": round(end - done[-1][0]), "items": len(done),
            "seconds_per_item": round((end - start) / len(done), 3), "preview_seconds_per": split(rows),
            "preview_disk_mb": round(sum(f.stat().st_size for d in ("previews", "frames")
                                         for f in (year_dir / d).glob("*.jpg")) / 1e6)}


def records(path):
    with open(path) as lines:
        for line in lines:
            try:
                yield json.loads(line)
            except json.JSONDecodeError:
                continue  # the last line of a running session can be incomplete


def is_filter(path, period):
    """Whether the session marked this year or month, or a month of this year."""
    names = [period] + ([f"{period}-{m:02}" for m in range(1, 13)] if len(period) == 4 else [])
    for record in records(path):
        if record.get("type") == "user":
            content = record["message"]["content"]
            text = content if isinstance(content, str) else json.dumps(content)
            return any(text.startswith(f"Mark the photos and videos of {name}.") for name in names)
    return False


def tokens_of(usage):
    """On some turns the top-level counts are zero and the real ones are in "iterations"."""
    def one(part):
        total = part.get("cache_creation_input_tokens") or 0
        hour = min(total, (part.get("cache_creation") or {}).get("ephemeral_1h_input_tokens") or 0)
        return {"input": part.get("input_tokens") or 0, "cache_write_5m": total - hour, "cache_write_1h": hour,
                "cache_read": part.get("cache_read_input_tokens") or 0, "output": part.get("output_tokens") or 0}
    return add(one(part) for part in usage.get("iterations") or [usage])


def compactions(path):
    """Tokens of the calls that summarized a full context; they are logged beside the session."""
    log = path.with_suffix("") / "subagents/model-calls/calls.jsonl.record"
    calls = [r["attachment"] for r in records(log) if r.get("type") == "attachment"] if log.exists() else []
    return [tokens_of(c["came"]["usage"]) for c in calls if (c.get("came") or {}).get("usage")]


def dollars(tokens):
    return sum(tokens[k] * PRICES[k] for k in PRICES) / 1e6


def add(parts):
    parts = list(parts)
    return {k: sum(p[k] for p in parts) for k in PRICES}


def session(path):
    """Requests (one per message id), saved batches and image reads of one session, in time order."""
    requests, batches, calls, images = {}, [], {}, 0
    first = last = None
    for record in records(path):
        if record.get("type") not in ("user", "assistant") or "timestamp" not in record:
            continue
        at = datetime.fromisoformat(record["timestamp"].replace("Z", "+00:00")).timestamp()
        first, last = first or at, at
        content = record["message"]["content"]
        blocks = [] if isinstance(content, str) else content
        if record["type"] == "assistant":
            if record["message"].get("model") not in (MODEL, "<synthetic>"):
                sys.exit(f"{path.name} used {record['message'].get('model')}; add its prices first.")
            if record["message"].get("model") == MODEL:
                requests[record["message"]["id"]] = (at, tokens_of(record["message"]["usage"]))
        for block in blocks:
            if block["type"] == "tool_use":
                calls[block["id"]] = block["input"]
                images += block["name"] == "Read"
            elif block["type"] == "tool_result":
                command = calls.get(block["tool_use_id"], {}).get("command", "")
                text = json.dumps(block["content"])
                if " mark " in command and "Saved " in text:
                    marks = json.loads(command[command.index("{"):command.rindex("}") + 1])
                    ids = marks.get("keep", []) + [e["id"] for k in ("delete", "maybe") for e in marks.get(k, [])]
                    batches.append((at, ids))
    return requests, batches, images, first, last


def filter_metrics(paths, kind):
    rows_time, rows_cost, rows_new, all_requests, series, compacting = [], [], [], [], [], []
    photos = videos = images = 0
    seconds = 0.0
    for path in paths:
        requests, batches, reads, first, last = session(path)
        images += reads
        compacting += compactions(path)
        seconds += (batches[-1][0] if batches else last) - first
        ordered = sorted(requests.values(), key=lambda r: r[0])
        all_requests += [tokens for _, tokens in ordered]
        before = first
        for at, ids in batches:
            if any(i not in kind for i in ids):
                sys.exit("Some marked items are no longer in the scan. Measure before deleting and scanning again.")
            part = add(tokens for t, tokens in ordered if before < t <= at)
            v = sum(kind[i] == "video" for i in ids); p = len(ids) - v
            photos += p; videos += v
            rows_time.append((p, v, at - before)); rows_cost.append((p, v, dollars(part)))
            rows_new.append((p, v, part["cache_write_1h"] + part["cache_write_5m"] + part["input"] + part["output"]))
            series.append({"items": p + v, "seconds": round(at - before, 1), "dollars": round(dollars(part), 4)})
            before = at
    total, count = add(all_requests + compacting), photos + videos
    if not count:
        return None
    tenth = max(1, len(series) // 10)
    per_item = lambda part: round(sum(b["dollars"] for b in part) / sum(b["items"] for b in part), 5)
    return {"sessions": len(paths), "requests": len(all_requests), "compactions": len(compacting),
            "compaction_dollars": round(dollars(add(compacting)), 2), "images_read": images, "batches": len(series),
            "photos": photos, "videos": videos, "total_seconds": round(seconds),
            "seconds_per_item": round(seconds / count, 3), "seconds_per": split(rows_time),
            "tokens": total, "tokens_total": sum(total.values()),
            "tokens_without_cache_reads": sum(total.values()) - total["cache_read"],
            "new_tokens_per": split(rows_new), "peak_context": max(sum(t.values()) - t["output"] for t in all_requests),
            "api_dollars": {**{k: round(total[k] * PRICES[k] / 1e6, 2) for k in PRICES}, "total": round(dollars(total), 2)},
            "api_dollars_per_item": round(dollars(total) / count, 5), "api_dollars_per": split(rows_cost),
            "dollars_per_item_first_tenth": per_item(series[:tenth]), "dollars_per_item_last_tenth": per_item(series[-tenth:]),
            "batch_series": series}


def main():
    if len(sys.argv) != 2 or not re.fullmatch(r"\d{4}(-(0[1-9]|1[0-2]))?", sys.argv[1]):
        sys.exit(__doc__)
    period = sys.argv[1]
    year, _, month = period.partition("-")
    year_dir = ROOT / "data" / year
    items = json.loads((year_dir / "scan.json").read_text())["items"]
    paths = sorted(p for p in LOGS.glob("*.jsonl") if is_filter(p, period))
    result = {"period": period, "measured_at": datetime.now().astimezone().isoformat(timespec="seconds"),
              "prices_per_million": PRICES, "scan": None if month else scan_metrics(year_dir, items),
              "filter": filter_metrics(paths, {i["id"]: i["kind"] for i in items}) if paths else None}
    (year_dir / (f"metrics-{month}.json" if month else "metrics.json")).write_text(json.dumps(result, indent=1))
    shown = {**result, "filter": {k: v for k, v in (result["filter"] or {}).items() if k != "batch_series"}}
    print(json.dumps(shown, indent=1))


if __name__ == "__main__":
    main()
