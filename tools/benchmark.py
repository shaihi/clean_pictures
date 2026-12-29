#!/usr/bin/env python3
"""Tests a model on frozen photos whose owner has already decided, to compare new models with earlier ones.

    python3 tools/benchmark.py report
    python3 tools/benchmark.py run claude claude-opus-5-6 --effort high
    python3 tools/benchmark.py run codex gpt-6.3-astra --effort medium --set 2015-large
    python3 tools/benchmark.py run gemini gemini-4-neon-high --set 2020

The photos are private, so they are in data/benchmark and not in the repository. Each set is a folder with
batches.json, labels.json and one folder per batch with prompt.txt, sheet.jpg and perhaps larger views.
A run sends the pictures to the company of the model, through your own plan. It continues where it stopped.
Use --repeat 2 to run the same model again and see how much its score varies by chance.
"""
import argparse
import json
import os
import re
import shutil
import statistics
import subprocess
import sys
import tempfile
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(os.environ.get("CLEAN_BENCHMARK", Path(__file__).resolve().parent.parent / "data/benchmark"))
ATTEMPTS = 3
LIMIT = 600
# With one of these set, the run would be billed outside the subscription.
BILLING = re.compile(r"^(ANTHROPIC_(API_KEY|AUTH_TOKEN|BASE_URL)|CLAUDE_CODE_USE_\w+|OPENAI_(API_KEY|BASE_URL)|"
                     r"CODEX_(API_KEY|ACCESS_TOKEN)|GEMINI_API_KEY|GOOGLE_(API_KEY|GEMINI_BASE_URL|CLOUD_\w+)|AGY_ADC_AUTH)$")
GEMINI_SETTINGS = json.dumps({
    "agentMode": "", "toolPermission": "request-review", "allowNonWorkspaceAccess": False, "trustedWorkspaces": [],
    "permissions": {"allow": [], "deny": ["command(*)", "write_file(*)", "read_url(*)", "execute_url(*)",
                                          "download_url(*)", "mcp(*)"]}})


# Scoring

def score(marks, labels):
    """Compares marks with what the owner did. Only photos with a mark count, so a partial run can be scored."""
    ids = [i for i in labels if i in marks]
    verdict = {i: marks[i]["verdict"] for i in ids}
    gone = [i for i in ids if labels[i]["deleted"]]
    marked = [i for i in ids if verdict[i] == "delete"]
    wrong = [i for i in marked if not labels[i]["deleted"]]
    return {"photos": len(ids), "gone": len(gone), "marked": len(marked),
            "found": sum(verdict[i] == "delete" for i in gone), "unsure": sum(verdict[i] == "maybe" for i in gone),
            "wrong": len(wrong), "unreviewed": sum(not labels[i]["reviewed"] for i in wrong)}


def percent(part, whole):
    return f"{part / whole:.0%}" if whole else "-"


# Answers

def parse(answer, need):
    """The marks in an answer, or a ValueError that says what is wrong with it."""
    start, end = answer.find("{"), answer.rfind("}")
    if start < 0 or end < start:
        raise ValueError("no JSON in the answer")
    data = json.loads(answer[start:end + 1])
    entries = [(int(i), {"verdict": "keep"}) for i in data.get("keep", [])]
    for verdict in ("delete", "maybe"):
        entries += [(int(e["id"]), {**e, "verdict": verdict}) for e in data.get(verdict, [])]
    marks = dict(entries)
    problems = {"twice": len(entries) - len(marks), "missing": sorted(set(need) - set(marks))}
    if any(problems.values()):
        raise ValueError(f"incomplete answer: {problems}")
    return {i: marks[i] for i in need}


# Programs

def claude(model, effort, folder, prompt):
    """Reading is limited to the folder it runs in. The session is not saved, because it contains the pictures."""
    out = execute(["claude", "-p", "--model", model, *(["--effort", effort] if effort else []),
                   "--no-session-persistence", "--setting-sources", "project", "--strict-mcp-config",
                   "--permission-mode", "dontAsk", "--tools", "Read", "--output-format", "json"],
                  folder, "Look at the image @sheet.jpg, then do this task.\n\n" + prompt)
    result = json.loads(out)
    if isinstance(result, list):  # With "verbose" in the user's settings it prints every event.
        result = next(event for event in reversed(result) if event.get("type") == "result")
    if result.get("is_error"):
        raise RuntimeError(result.get("result"))
    used = list(result.get("modelUsage", {}))
    if not any(name.startswith(model) for name in used):
        raise RuntimeError(f"asked for {model}, answered by {used}")
    return result["result"], {"models": used, **result["usage"]}


def codex(model, effort, folder, prompt):
    out = execute(["codex", "exec", "--model", model, *(["--effort", effort] if effort else []), "--json", "--ephemeral",
                   "--skip-git-repo-check", "--ignore-user-config", "--ignore-rules", "--no-subagents",
                   "--web-search", "disabled", "--sandbox", "read-only", "--image", "sheet.jpg", "-"], folder, prompt)
    events = [json.loads(line) for line in out.splitlines() if line.startswith("{")]
    texts = [e["item"]["text"] for e in events if e.get("type") == "item.completed" and e["item"].get("type") == "agent_message"]
    usage = [e["usage"] for e in events if e.get("type") == "turn.completed"]
    if not texts or not usage:
        raise RuntimeError(json.dumps(events[-1:]))
    return texts[-1], usage[-1]


def gemini(model, effort, folder, prompt):
    """The effort is part of the name of a Gemini model."""
    if effort:
        sys.exit("The effort of Gemini is part of the model name, as in gemini-4-neon-high.")
    try:
        out = execute(["agy", "--model", model, "--output-format", "json", "--no-server", "--new-project",
                       "--disable-slash-commands", "--sandbox", "--settings", GEMINI_SETTINGS, "--print",
                       "Look at @sheet.jpg\n\n" + prompt.replace("@", "(at)")], folder)
    finally:
        forget_gemini(Path(folder).name)
    result = json.loads(out)
    if result.get("status") != "SUCCESS":
        raise RuntimeError(result.get("error"))
    return result["response"], result.get("usage")


def forget_gemini(folder, home=Path.home() / ".gemini"):
    """The Antigravity CLI always keeps the text and the pictures. This removes them, as GeminiHistory.swift does."""
    data = home / "antigravity-cli"
    try:
        known = json.loads((data / "cache/last_conversations.json").read_text())
    except (OSError, ValueError):
        known = {}
    for conversation in [i for path, i in known.items() if Path(path).name == folder and re.fullmatch(r"[0-9a-fA-F-]{36}", i)]:
        shutil.rmtree(data / "brain" / conversation, ignore_errors=True)
        for ending in ("", "-shm", "-wal"):
            (data / "conversations" / f"{conversation}.db{ending}").unlink(missing_ok=True)
    for project in (home / "config/projects").glob("*.json"):
        if folder in project.read_text(errors="ignore"):
            project.unlink()


PROGRAMS = {"claude": claude, "codex": codex, "gemini": gemini}


def execute(command, folder, text=None):
    environment = {k: v for k, v in os.environ.items() if not BILLING.match(k)}
    done = subprocess.run(command, input=text or "", capture_output=True, text=True, timeout=LIMIT, cwd=folder, env=environment)
    if done.returncode:
        raise RuntimeError((done.stdout + done.stderr).strip()[-500:])
    return done.stdout


# Running

def judge(ask, model, effort, source, batch):
    tries = []
    for _ in range(ATTEMPTS):
        # A copy, so the model has no path to the labels.
        with tempfile.TemporaryDirectory(prefix="clean-benchmark-") as folder:
            for picture in source.glob("*.jpg"):
                shutil.copy(picture, folder)
            start = time.time()
            try:
                answer, usage = ask(model, effort, folder, (source / "prompt.txt").read_text())
                tries.append({"s": round(time.time() - start, 1), "usage": usage})
                return {"batch": batch["n"], "marks": parse(answer, batch["need"]), "tries": tries}
            except (ValueError, KeyError, TypeError, RuntimeError, subprocess.TimeoutExpired) as error:
                tries.append({"s": round(time.time() - start, 1), "error": str(error)[:500]})
    return {"batch": batch["n"], "marks": None, "tries": tries}


def rows(path):
    return [json.loads(line) for line in path.read_text().splitlines()] if path.exists() else []


def run(args):
    folder = ROOT / args.set
    name = "_".join([args.assistant, args.model.replace("/", "-")] + [str(p) for p in (args.effort, args.repeat) if p])
    path = ROOT / "results" / args.set / f"{name}.jsonl"
    path.parent.mkdir(parents=True, exist_ok=True)
    done = {row["batch"] for row in rows(path)}
    waiting = [b for b in json.loads((folder / "batches.json").read_text()) if b["n"] not in done][:args.limit]
    failed = []

    def work(batch):
        # After a failure, such as a usage limit, the rest would fail too.
        return None if failed else judge(PROGRAMS[args.assistant], args.model, args.effort, folder / f"b{batch['n']}", batch)

    with ThreadPoolExecutor(args.parallel) as pool, open(path, "a") as out:
        for row in pool.map(work, waiting):
            if row and row["marks"]:
                out.write(json.dumps(row) + "\n")
                out.flush()
                print(f"batch {row['batch']}: {row['tries'][-1]['s']} s", flush=True)
            elif row:
                failed.append(row)
                print(f"batch {row['batch']} failed: {row['tries'][-1]['error']}", file=sys.stderr)
    report(args.set)
    if failed:
        sys.exit("Stopped after a failure. Run the same command again to continue.")


def report(only=None):
    for folder in sorted(p.parent for p in ROOT.glob("*/labels.json")):
        if only and folder.name != only:
            continue
        labels = json.loads((folder / "labels.json").read_text())
        print(f"\n{folder.name}: {len(labels)} photos, {sum(l['deleted'] for l in labels.values())} deleted by the owner")
        print(f"{'':52}{'found':>6}{'unsure':>8}{'wrong':>7}{'not reviewed':>14}{'correct':>9}{'s/batch':>9}{'photos':>8}")
        table = []
        for path in (ROOT / "results" / folder.name).glob("*.jsonl"):
            results = rows(path)
            c = score({i: m for row in results for i, m in row["marks"].items()}, labels)
            seconds = [sum(t["s"] for t in row["tries"]) for row in results if row["tries"]]
            table.append((c["found"] / c["gone"] if c["gone"] else 0, path.stem, c, seconds))
        for _, name, c, seconds in sorted(table, key=lambda row: row[0], reverse=True):
            print(f"{name:52}{percent(c['found'], c['gone']):>6}{percent(c['unsure'], c['gone']):>8}{c['wrong']:>7}"
                  f"{c['unreviewed']:>14}{percent(c['found'], c['marked']):>9}"
                  f"{f'{statistics.median(seconds):.0f}' if seconds else '-':>9}{c['photos']:>8}")
    print("\nfound: deleted photos it marked delete. wrong: marked delete, but the owner kept them. not reviewed: those of\n"
          "the wrong ones that no earlier model had suggested, so the owner never decided about them. app-session: marked\n"
          "in the app with larger views and videos, so not the same conditions.")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("report")
    options = commands.add_parser("run")
    options.add_argument("assistant", choices=PROGRAMS)
    options.add_argument("model")
    options.add_argument("--effort")
    options.add_argument("--set", default="2015")
    options.add_argument("--repeat", type=int)
    options.add_argument("--limit", type=int, help="number of batches, for a trial")
    options.add_argument("--parallel", type=int, default=3)
    args = parser.parse_args()
    if not ROOT.is_dir():
        sys.exit(f"There is no benchmark in {ROOT}.")
    os.umask(0o077)
    run(args) if args.command == "run" else report()


if __name__ == "__main__":
    main()
