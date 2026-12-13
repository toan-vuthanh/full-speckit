#!/usr/bin/env python3
"""Full Speckit operations loop: production feedback in, retrospective out.

    ops.py intake <file|-> --title "..." [--source alert|log|ticket|user] [--run]
        Redacts secrets and personal data, writes .specify/intake/<date>-<slug>.md as a bug
        report, and prints (or with --run starts) the gated `bugfix` workflow through the
        harness launcher.
    ops.py retro <feature> [--save-lessons]
        Builds .specify/retro/<feature>.md from the trace, the workflow run logs and the
        harness logs, with rule-based improvement proposals. --save-lessons appends the
        proposals to .specify/memory/project-memory.md (section "Bài học").
"""
import argparse
import datetime
import json
import os
import pathlib
import re
import shlex
import subprocess
import sys
import unicodedata

def _load_trace():
    # trace.py sits next to this file; load it under its own name (the stdlib has a 'trace').
    import importlib.util
    path = pathlib.Path(__file__).resolve().parent / "trace.py"
    spec = importlib.util.spec_from_file_location("full_speckit_trace", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


tracing = _load_trace()

MAX_LINES, MAX_CHARS = 300, 30000
REDACTIONS = [
    # Private key blocks first: whole block, or to the end when the END line is missing.
    (re.compile(r"-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----[\s\S]*?(?:-----END [A-Z0-9 ]*PRIVATE KEY-----|\Z)"), "[REDACTED-PRIVATE-KEY]"),
    (re.compile(r"(?i)\b(authorization)\s*[:=]\s*(bearer|basic|token)?\s*[^\s,;]+"), r"\1: [REDACTED]"),
    (re.compile(r"(?i)\b(bearer)\s+[A-Za-z0-9._~+/=-]{8,}"), r"\1 [REDACTED]"),
    # KEY=value, key: value, "key": "value": the key may carry a prefix (DB_PASSWORD,
    # AWS_SECRET_ACCESS_KEY, x-api-key); a quoted value is redacted whole, spaces included.
    (re.compile(r"(?i)\b([A-Za-z0-9_.-]*?(?:password|passwd|passphrase|pwd|secret|token|api[_-]?key|access[_-]?key"
                r"|client[_-]?secret|private[_-]?key|credentials?|connection[_-]?string))"
                r"(\"?'?\s*[:=]\s*)(\"[^\"\n]*\"|'[^'\n]*'|[^\s\"',;&]+)"), r"\1\2[REDACTED]"),
    (re.compile(r"(?i)\b(AccountKey|SharedAccessKey|SharedAccessSignature|sig)=[^;&\s\"']+"), r"\1=[REDACTED]"),
    (re.compile(r"\beyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]+"), "[REDACTED-JWT]"),
    (re.compile(r"\b(AKIA|ASIA)[A-Z0-9]{16}\b"), "[REDACTED-AWS-KEY]"),
    (re.compile(r"\bAIza[0-9A-Za-z_-]{35}"), "[REDACTED-GOOGLE-KEY]"),
    (re.compile(r"https://hooks\.slack\.com/services/[A-Za-z0-9/_-]+"), "[REDACTED-WEBHOOK]"),
    (re.compile(r"\b(gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|xox[abprs]-[A-Za-z0-9-]{10,}|sk-[A-Za-z0-9_-]{20,}"
                r"|(?:sk|rk)_(?:live|test)_[A-Za-z0-9]{16,}|glpat-[A-Za-z0-9_-]{20,}|npm_[A-Za-z0-9]{36})\b"), "[REDACTED-TOKEN]"),
    (re.compile(r"(?i)\b([a-z][a-z0-9+.-]*://)[^\s:/@]+:[^\s@/]+@"), r"\1[REDACTED]@"),
    (re.compile(r"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"), "[EMAIL]"),
    (re.compile(r"\b(?:\d[ -]?){13,19}\b"), "[NUMBER]"),
]


def redact(text):
    count = 0
    for pattern, replacement in REDACTIONS:
        text, hits = pattern.subn(replacement, text)
        count += hits
    return text, count


def shell_join(parts):
    """A command line the user can paste into their shell (PowerShell/cmd on Windows)."""
    if os.name == "nt":
        return " ".join(part if re.fullmatch(r"[A-Za-z0-9_./:=-]+", part) else '"' + part.replace('"', '""') + '"' for part in parts)
    return " ".join(shlex.quote(part) for part in parts)


def slugify(text, fallback="incident"):
    text = text.replace("đ", "d").replace("Đ", "D")
    text = unicodedata.normalize("NFKD", text).encode("ascii", "ignore").decode("ascii").lower()
    return re.sub(r"[^a-z0-9]+", "-", text).strip("-")[:40].rstrip("-") or fallback


def now():
    return datetime.datetime.now(datetime.timezone.utc)


def command_intake(project, args):
    raw = sys.stdin.read() if args.source_file == "-" else pathlib.Path(args.source_file).read_text(encoding="utf-8", errors="replace")
    # Redact the whole text before cutting it: a cut can split a key name or a key block and
    # hide the secret from the patterns.
    redacted, hits = redact(raw)
    lines = redacted.splitlines()
    truncated = len(lines) > MAX_LINES or len(redacted) > MAX_CHARS
    excerpt = "\n".join(lines[-MAX_LINES:])[-MAX_CHARS:]
    title, title_hits = redact(args.title)
    hits += title_hits
    # The slug names the file, the branch and the worktree: never build it from secrets.
    slug = slugify(redact(args.slug)[0] if args.slug else title)
    stamp = now()
    out = project / ".specify" / "intake"
    out.mkdir(parents=True, exist_ok=True)
    target = out / f"{stamp:%Y%m%d-%H%M%S}-{slug}.md"
    fence = "````" if "```" in excerpt else "```"
    body = [
        f"# Bug report: {title}", "",
        f"- Source: {args.source}" + (f" ({pathlib.Path(args.source_file).name})" if args.source_file != "-" else ""),
        f"- Received: {stamp.isoformat(timespec='seconds')}",
        f"- Slug: `{slug}`",
        f"- Redactions applied: {hits}" + (f"; evidence truncated to the last {MAX_LINES} lines" if truncated else ""), "",
        "## Observed", "", f"{title}", "",
        "## Expected", "", "_To be confirmed during assessment._", "",
        "## Evidence (redacted)", "", fence, excerpt, fence, "",
        "## Notes for the assessing agent", "",
        "- Reproduce from the evidence before changing code; link the root cause to the requirement (FR-###) it breaks, if any.",
        "- Do not copy raw production data into specs, tests or commits.", "",
    ]
    target.write_text("\n".join(body), encoding="utf-8")
    relative = target.relative_to(project).as_posix()
    print(f"[ops] bug report -> {relative} ({hits} redaction(s))")
    report = f"See {relative}: {title}"
    launcher = project / ".specify" / "harness" / "run_workflow.py"
    bugfix = project / ".specify" / "workflows" / "bugfix" / "workflow.yml"
    # --include: the worktree only has committed files, and the report is new.
    run_arguments = ["run", report, "--workflow", "bugfix", "--name", f"bug-{slug}", "-i", f"slug={slug}", "--include", relative]
    command = [sys.executable, str(launcher), *run_arguments]
    if not bugfix.is_file():
        print("[ops] Workflow 'bugfix' is not installed in this project (profile without the bug extension or -SkipWorkflows).")
        print("[ops] Hand the report to the support flow agent instead, e.g. speckit-role-sp.")
        return 0
    if not launcher.is_file():
        print("[ops] Next: " + shell_join(["specify", "workflow", "run", "bugfix", "-i", f"report={report}", "-i", f"slug={slug}"]))
        return 0
    if not args.run:
        print("[ops] Next:")
        print("      " + shell_join(["python", ".specify/harness/run_workflow.py", *run_arguments]))
        return 0
    return subprocess.run(command, cwd=project).returncode


def duration(start, end):
    try:
        delta = datetime.datetime.fromisoformat(end) - datetime.datetime.fromisoformat(start)
        return delta.total_seconds()
    except (TypeError, ValueError):
        return None


def human(seconds):
    if seconds is None:
        return "n/a"
    minutes, second = divmod(int(seconds), 60)
    hours, minute = divmod(minutes, 60)
    return f"{hours}h{minute:02d}m" if hours else f"{minute}m{second:02d}s"


def step_durations(events):
    started, result = {}, []
    for event in events:
        step = event.get("step_id")
        if event.get("event") == "step_started":
            started[step] = (event.get("timestamp"), event.get("type"))
        elif event.get("event") == "step_completed" and step in started:
            begin, kind = started.pop(step)
            result.append({"step": step, "type": kind, "status": event.get("status"), "seconds": duration(begin, event.get("timestamp"))})
    return result


def proposals(feature, findings, runs, steps):
    items = []
    rules = {f["rule"] for f in findings}
    uncovered = [f for f in findings if f["rule"] == "requirement-uncovered"]
    untested = [f for f in findings if f["rule"] == "requirement-untested"]
    if uncovered:
        items.append(f"{len(uncovered)} requirement chưa có task: yêu cầu bước tasks ghi ID requirement cho mọi task và chạy analyze trước gate review-tasks.")
    if "unknown-requirement" in rules:
        items.append("Task tham chiếu requirement không tồn tại: giữ ID requirement ổn định sau khi spec được duyệt; đổi spec thì chạy lại tasks.")
    if untested:
        items.append(f"{len(untested)} requirement chưa có test tham chiếu: thêm vào constitution quy tắc 'mỗi FR có ít nhất một test ghi `<số feature>:FR-###`'.")
    if "tasks-stale" in rules:
        items.append("Spec đổi sau khi đã có tasks: khi sửa spec ở giai đoạn sau, chạy lại tasks và analyze trước khi implement tiếp.")
    if "task-without-commit" in rules:
        items.append("Commit chưa ghi task ID: quy ước commit dạng `<số feature> T012: ...` để truy vết tự động.")
    rejects = [(run["run"], gate["gate"]) for run in runs for gate in run["gates"] if gate["outcome"] == "reject"]
    for run_id, gate in rejects:
        items.append(f"Gate `{gate}` bị reject (run {run_id}): ghi lý do reject vào mục Bài học để lần sau agent tránh lặp lại.")
    failed = [step for step in steps if step["status"] == "failed"]
    if any(step["step"].startswith("check-") for step in failed):
        items.append("Bước check-* thất bại: agent không tạo được artifact (thường do quyền hoặc hook). Chạy workflow qua `run_workflow.py` để có quyền đúng.")
    if any("State save failed" in str(run.get("error")) for run in runs):
        items.append("Spec Kit không lưu được trạng thái run trên Windows (file bị khóa); launcher đã tự sửa. Cân nhắc loại trừ thư mục project khỏi quét antivirus thời gian thực.")
    slow = [step for step in steps if step["seconds"] and step["seconds"] > 900 and step["type"] != "gate"]
    for step in slow:
        items.append(f"Bước `{step['step']}` mất {human(step['seconds'])}: chia nhỏ feature hoặc tasks để mỗi bước agent ngắn hơn.")
    open_tasks = [task for task in feature["tasks"].values() if not task["done"]]
    if feature["tasks"] and open_tasks and any(task["done"] for task in feature["tasks"].values()):
        items.append(f"Còn {len(open_tasks)} task chưa xong: xác nhận đó là phạm vi cố ý để lại (ghi lý do) hay cần làm tiếp.")
    return items


def command_retro(project, args):
    parsed = tracing.build(project, args.feature)
    feature = parsed[0]
    findings = tracing.check(project, parsed)
    runs = tracing.workflow_runs(project, feature["name"])
    steps = [step for run in runs for step in step_durations(run["events"])]
    agent_steps = [step for step in steps if step["type"] == "command" and step["seconds"]]
    tasks = feature["tasks"].values()
    functional = [r for r in feature["requirements"].values() if not r["id"].startswith("SC-")]
    tested = [r for r in functional if r["tests"]]
    usage = {}
    for line in tracing.read(project / ".specify" / "harness" / "logs" / "tool-usage.jsonl").splitlines():
        try:
            entry = json.loads(line)
        except ValueError:
            continue
        usage[entry.get("agent", "?")] = usage.get(entry.get("agent", "?"), 0) + 1
    items = proposals(feature, findings, runs, steps)
    lines = [f"# Retro: {feature['name']}", "", f"{feature['title']}", "",
             f"Generated {now().isoformat(timespec='seconds')}. Proposals are suggestions: a person decides what becomes a rule.", "",
             "## Số liệu", "",
             "| Chỉ số | Giá trị |", "|---|---|",
             f"| Requirement (FR/NFR) | {len(functional)} |",
             f"| Requirement có test | {len(tested)}/{len(functional)} |",
             f"| Task xong | {sum(t['done'] for t in tasks)}/{len(feature['tasks'])} |",
             f"| Workflow run | {len(runs)} ({', '.join(sorted({str(r['status']) for r in runs})) or '-'}) |",
             f"| Gate reject | {sum(g['outcome'] == 'reject' for r in runs for g in r['gates'])} |",
             f"| Bước thất bại | {sum(s['status'] == 'failed' for s in steps)} |",
             f"| Thời gian các bước agent | {human(sum(s['seconds'] for s in agent_steps)) if agent_steps else 'n/a'} |",
             f"| Lần dùng tool (toàn project) | {', '.join(f'{k}: {v}' for k, v in sorted(usage.items())) or 'n/a'} |", ""]
    if agent_steps:
        lines += ["## Thời gian từng bước agent", "", "| Bước | Trạng thái | Thời gian |", "|---|---|---|"]
        lines += [f"| {s['step']} | {s['status']} | {human(s['seconds'])} |" for s in agent_steps] + [""]
    lines += ["## Drift", ""]
    lines += [f"- **{f['level']}** `{f['rule']}`: {f['message']}" for f in findings if f["level"] != "info"] or ["- Không có"]
    lines += ["", "## Đề xuất cải tiến", ""]
    lines += [f"- [ ] {item}" for item in items] or ["- Không có đề xuất: feature đi đủ quy trình."]
    out = project / ".specify" / "retro"
    out.mkdir(parents=True, exist_ok=True)
    target = out / f"{feature['name']}.md"
    target.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"[ops] retro -> {target.relative_to(project).as_posix()} ({len(items)} proposal(s))")
    if args.save_lessons and items:
        memory = project / ".specify" / "memory" / "project-memory.md"
        memory.parent.mkdir(parents=True, exist_ok=True)
        text = memory.read_text(encoding="utf-8") if memory.is_file() else "# Bộ nhớ dự án\n"
        if "## Bài học" not in text:
            text = text.rstrip("\n") + "\n\n## Bài học\n"
        entry = "\n".join(f"- {now():%Y-%m-%d} [{feature['name']}] {item}" for item in items)
        head, _, tail = text.partition("## Bài học\n")
        memory.write_text(f"{head}## Bài học\n{entry}\n{tail}", encoding="utf-8")
        print(f"[ops] {len(items)} lesson(s) added to .specify/memory/project-memory.md; review and prune them.")
    return 0


def main(argv=None):
    for stream in (sys.stdout, sys.stderr):
        if hasattr(stream, "reconfigure"):
            stream.reconfigure(encoding="utf-8")
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--project", type=pathlib.Path)
    commands = parser.add_subparsers(dest="command", required=True)
    intake = commands.add_parser("intake", help="turn an alert, log or ticket into a redacted bug report")
    intake.add_argument("source_file", help="file with the alert/log/ticket text, or - for stdin")
    intake.add_argument("--title", required=True, help="one-line summary of the problem")
    intake.add_argument("--source", default="log", choices=["alert", "log", "ticket", "user"])
    intake.add_argument("--slug", help="short kebab-case name (default: from the title)")
    intake.add_argument("--run", action="store_true", help="start the bugfix workflow through the harness launcher")
    retro = commands.add_parser("retro", help="write a retrospective for a feature")
    retro.add_argument("feature")
    retro.add_argument("--save-lessons", action="store_true")
    args = parser.parse_args(argv)
    project = (args.project or tracing.project_root()).resolve()
    return command_intake(project, args) if args.command == "intake" else command_retro(project, args)


if __name__ == "__main__":
    sys.exit(main())
