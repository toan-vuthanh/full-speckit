#!/usr/bin/env python3
"""Full Speckit traceability: requirement -> task -> test -> commit, drift checks and evidence.

    trace.py build    [--feature F]                 write .specify/trace/trace.json and <feature>.md
    trace.py check    [--feature F] [--base REF] [--strict] [--json]
    trace.py evidence <feature>                     write .specify/trace/evidence/<feature>.md

Conventions (the governance preset asks for them):
  spec.md   - **FR-001**: ...   / - **SC-001**: ...   (stable IDs; NFR-### also accepted)
  tasks.md  - [x] T012 [US1] Implement login in src/auth.py (FR-001, FR-003)
  tests     mention the requirement, qualified with the feature number when a project has
            several features: "001:FR-001" (also 001/FR-001, 001-FR-001). An unqualified
            FR-001 counts for the feature whose number or name appears in the test's path
            or text, or for the only feature.
  commits   mention the task ID, e.g. "001 T012: add login endpoint".

check exits 1 when it finds an error (uncovered or unknown requirement; with --strict also
requirements without tests, code changes without a spec change, and a --base it cannot
diff against), so CI can block a PR. Exit 2 means a usage error (e.g. an unknown --feature).
"""
import argparse
import datetime
import json
import os
import pathlib
import re
import subprocess
import sys

REQUIREMENT_DEF = re.compile(r"^\s*[-*]\s*\*\*((?:FR|NFR|SC)-\d{3})\*\*\s*:?\s*(.*)$")
REQUIREMENT_REF = re.compile(r"\b((?:FR|NFR|SC)-\d{3})\b")
QUALIFIED_REF = re.compile(r"\b(\d{3})[:/-]((?:FR|NFR|SC)-\d{3})\b")
TASK_LINE = re.compile(r"^\s*[-*]\s*\[([ xX])\]\s*(T\d{3,})\b(.*)$")
STORY = re.compile(r"\[(US\d+)\]")
TASK_REF = re.compile(r"\b(T\d{3,})\b")
TEST_NAME = re.compile(r"(^|/)(tests?|__tests__|spec|e2e)/|(^|/)test_[^/]+$|_test\.[a-z]+$|\.(test|spec)\.[a-z]+$", re.I)
TEXT_SUFFIXES = {".py", ".js", ".jsx", ".ts", ".tsx", ".mjs", ".cjs", ".java", ".kt", ".cs", ".go", ".rb", ".php",
                 ".rs", ".swift", ".scala", ".feature", ".robot", ".md", ".yml", ".yaml", ".json", ".sh", ".ps1"}
SKIP_DIRS = {".git", "node_modules", ".venv", "venv", "dist", "build", ".specify", "target", "__pycache__", ".pytest_cache"}
# Paths that are not product code for the "code changed without a spec change" check.
NON_CODE = re.compile(r"^(specs/|docs/|\.specify/|\.claude/|\.github/|\.agents/|\.codex/|\.vscode/)|\.md$|(^|/)(LICENSE|CHANGELOG)[^/]*$", re.I)


def git(project, *arguments):
    try:
        # quotepath=off: non-ASCII paths come back as UTF-8, not as "\303\251"-escaped strings.
        result = subprocess.run(["git", "-c", "core.quotepath=off", *arguments], cwd=project, capture_output=True, text=True, encoding="utf-8", errors="replace")
    except OSError:
        return None
    return result.stdout if result.returncode == 0 else None


def read(path):
    try:
        return path.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return ""


def features(project, only=None):
    specs = project / "specs"
    found = sorted(path.parent for path in specs.glob("*/spec.md")) if specs.is_dir() else []
    if only:
        found = [path for path in found if path.name == only or path.name.split("-", 1)[0] == only]
        if not found:
            print(f"[trace] feature '{only}' not found under specs/", file=sys.stderr)
            sys.exit(2)
    return found


def parse_feature(project, directory):
    name = directory.name
    number = name.split("-", 1)[0] if re.match(r"^\d{3}-", name) else None
    spec = read(directory / "spec.md")
    title = next((line.lstrip("# ").strip() for line in spec.splitlines() if line.startswith("# ")), name)
    requirements = {}
    for line in spec.splitlines():
        match = REQUIREMENT_DEF.match(line)
        if match and match.group(1) not in requirements:
            requirements[match.group(1)] = {"id": match.group(1), "text": match.group(2).strip(), "tasks": [], "tests": []}
    tasks = {}
    tasks_path = directory / "tasks.md"
    for line in read(tasks_path).splitlines():
        match = TASK_LINE.match(line)
        if not match:
            continue
        rest = match.group(3)
        story = STORY.search(rest)
        tasks[match.group(2)] = {
            "id": match.group(2), "done": match.group(1).lower() == "x", "story": story.group(1) if story else None,
            "requirements": sorted(set(REQUIREMENT_REF.findall(rest))), "text": rest.strip(), "commits": [],
        }
    return {"name": name, "number": number, "title": title, "path": directory.relative_to(project).as_posix(),
            "hasTasks": tasks_path.is_file(), "requirements": requirements, "tasks": tasks}


def test_files(project):
    listed = git(project, "ls-files", "--cached", "--others", "--exclude-standard")
    if listed is not None:
        candidates = [line for line in listed.splitlines() if line]
    else:
        candidates = []
        for root, dirs, files in os.walk(project):
            dirs[:] = [d for d in dirs if d not in SKIP_DIRS]
            for file in files:
                candidates.append(pathlib.Path(root, file).relative_to(project).as_posix())
    return [path for path in candidates
            if TEST_NAME.search(path) and pathlib.PurePosixPath(path).suffix.lower() in TEXT_SUFFIXES
            and not path.startswith(("specs/", ".specify/"))]


def link_tests(project, parsed):
    by_number = {feature["number"]: feature for feature in parsed if feature["number"]}
    for path in test_files(project):
        text = read(project / path)
        for number, requirement in QUALIFIED_REF.findall(text):
            feature = by_number.get(number)
            tests = feature["requirements"][requirement]["tests"] if feature and requirement in feature["requirements"] else None
            if tests is not None and path not in tests:
                tests.append(path)
        unqualified = set(REQUIREMENT_REF.findall(QUALIFIED_REF.sub("", text)))
        if not unqualified:
            continue
        haystack = (path + "\n" + text).lower()
        owners = parsed if len(parsed) == 1 else [
            feature for feature in parsed
            if feature["name"].lower() in haystack or (feature["number"] and re.search(rf"\b{feature['number']}\b", haystack))]
        for feature in owners:
            for requirement in unqualified & set(feature["requirements"]):
                if path not in feature["requirements"][requirement]["tests"]:
                    feature["requirements"][requirement]["tests"].append(path)


def link_commits(project, parsed):
    log = git(project, "log", "--format=%H%x1f%s%x1f%b%x1e", "-n", "2000")
    if not log:
        return
    for record in log.split("\x1e"):
        parts = record.strip("\n").split("\x1f")
        if len(parts) < 2:
            continue
        sha, message = parts[0], " ".join(parts[1:])
        task_ids = set(TASK_REF.findall(message))
        if not task_ids:
            continue
        for feature in parsed:
            mentioned = feature["name"] in message or (feature["number"] and re.search(rf"\b{feature['number']}\b", message))
            if len(parsed) > 1 and not mentioned:
                continue
            for task_id in task_ids & set(feature["tasks"]):
                feature["tasks"][task_id]["commits"].append(sha[:12])


def build(project, only=None):
    parsed = [parse_feature(project, directory) for directory in features(project, only)]
    for feature in parsed:
        for task in feature["tasks"].values():
            for requirement in task["requirements"]:
                if requirement in feature["requirements"]:
                    feature["requirements"][requirement]["tasks"].append(task["id"])
    link_tests(project, parsed)
    link_commits(project, parsed)
    return parsed


def last_commit_time(project, path):
    value = git(project, "log", "-1", "--format=%ct", "--", path)
    return int(value.strip()) if value and value.strip() else None


def check(project, parsed, base=None, strict=False):
    findings = []

    def add(level, rule, feature, message):
        findings.append({"level": level, "rule": rule, "feature": feature, "message": message})

    for feature in parsed:
        name = feature["name"]
        functional = [r for r in feature["requirements"].values() if not r["id"].startswith("SC-")]
        if not feature["requirements"]:
            add("warning", "no-requirements", name, "spec.md has no **FR-###** requirement IDs")
        if not feature["hasTasks"]:
            add("info", "no-tasks", name, "tasks.md not created yet; coverage not checked")
            continue
        for requirement in functional:
            if not requirement["tasks"]:
                add("error", "requirement-uncovered", name, f"{requirement['id']} is not referenced by any task in tasks.md")
        for task in feature["tasks"].values():
            for reference in task["requirements"]:
                if reference not in feature["requirements"]:
                    add("error", "unknown-requirement", name, f"{task['id']} references {reference}, which spec.md does not define")
        if any(task["done"] for task in feature["tasks"].values()):
            for requirement in functional:
                if not requirement["tests"]:
                    add("error" if strict else "warning", "requirement-untested", name,
                        f"{requirement['id']} has no test that mentions it (use '{feature['number'] or name}:{requirement['id']}')")
        for task in feature["tasks"].values():
            if task["done"] and not task["commits"]:
                add("info", "task-without-commit", name, f"{task['id']} is done but no commit message mentions it")
        spec_time = last_commit_time(project, f"specs/{name}/spec.md")
        tasks_time = last_commit_time(project, f"specs/{name}/tasks.md")
        if spec_time and tasks_time and spec_time > tasks_time:
            add("warning", "tasks-stale", name, "spec.md changed after tasks.md was last committed; re-run tasks/analyze")
    if base:
        changed = git(project, "diff", "--name-only", f"{base}...HEAD")
        if changed is None:
            # Under --strict a missing base must not let the drift check pass silently.
            add("error" if strict else "warning", "base-unavailable", None,
                f"cannot diff against '{base}' (fetch it with full history)")
        else:
            files = [line for line in changed.splitlines() if line]
            code = [path for path in files if not NON_CODE.search(path) and not TEST_NAME.search(path)]
            spec_changes = [path for path in files if path.startswith("specs/")]
            tests = [path for path in files if TEST_NAME.search(path)]
            if code and not spec_changes:
                add("error" if strict else "warning", "code-without-spec", None,
                    f"{len(code)} code file(s) changed since {base} without a change under specs/ (e.g. {code[0]})")
            requirement_changes = [path for path in spec_changes if path.endswith("/spec.md")]
            if requirement_changes and not tests:
                add("warning", "spec-without-tests", None, f"{', '.join(requirement_changes)} changed since {base} but no test changed")
    return findings


def matrix(feature):
    lines = [f"# Trace: {feature['name']}", "", f"{feature['title']}", "",
             "| Requirement | Tasks | Done | Tests | Commits |", "|---|---|---|---|---|"]
    for requirement in feature["requirements"].values():
        tasks = [feature["tasks"][task_id] for task_id in requirement["tasks"]]
        done = f"{sum(task['done'] for task in tasks)}/{len(tasks)}" if tasks else "-"
        commits = sorted({sha for task in tasks for sha in task["commits"]})
        # Success criteria are measured, not implemented: no task is expected for them.
        no_tasks = "n/a (success criterion)" if requirement["id"].startswith("SC-") else "**none**"
        lines.append(f"| {requirement['id']} | {', '.join(requirement['tasks']) or no_tasks} | {done} | "
                     f"{', '.join(f'`{t}`' for t in requirement['tests']) or '-'} | {', '.join(commits[:5]) or '-'} |")
    return "\n".join(lines) + "\n"


def write_build(project, parsed):
    out = project / ".specify" / "trace"
    out.mkdir(parents=True, exist_ok=True)
    data = {"generatedAt": datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds"),
            "features": [{**feature, "requirements": list(feature["requirements"].values()), "tasks": list(feature["tasks"].values())}
                         for feature in parsed]}
    (out / "trace.json").write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    for feature in parsed:
        (out / f"{feature['name']}.md").write_text(matrix(feature), encoding="utf-8")
    return out


def workflow_runs(project, feature_name):
    """Runs whose state mentions the feature directory, with their gate outcomes."""
    runs_dir = project / ".specify" / "workflows" / "runs"
    result = []
    if not runs_dir.is_dir():
        return result
    for run in sorted(runs_dir.iterdir()):
        state_text = read(run / "state.json")
        if feature_name not in state_text:
            continue
        try:
            state = json.loads(state_text)
        except ValueError:
            continue
        events = []
        for line in read(run / "log.jsonl").splitlines():
            try:
                events.append(json.loads(line))
            except ValueError:
                pass
        inputs = state.get("inputs") or {}
        gates = []
        for event in events:
            if event.get("event") == "step_completed" and str(event.get("step_id", "")).startswith("review-"):
                # A pause means the gate was waiting; later events carry the verdict given on resume.
                status = event.get("status")
                verdict = inputs.get(event["step_id"].replace("-", "_") + "_verdict")
                outcome = "paused (waiting for review)" if status == "paused" else (verdict or status)
                gates.append({"gate": event["step_id"], "outcome": outcome, "time": event.get("timestamp")})
        result.append({"run": run.name, "workflow": state.get("workflow_id"), "status": state.get("status"),
                       "created": state.get("created_at"), "updated": state.get("updated_at"), "error": state.get("error"),
                       "events": events, "gates": gates})
    return result


def evidence(project, parsed, findings):
    feature = parsed[0]
    runs = workflow_runs(project, feature["name"])
    done = sum(task["done"] for task in feature["tasks"].values())
    lines = [f"# Evidence: {feature['name']}", "",
             f"- Feature: {feature['title']}",
             f"- Generated: {datetime.datetime.now(datetime.timezone.utc).isoformat(timespec='seconds')}",
             f"- Commit: {(git(project, 'rev-parse', '--short', 'HEAD') or 'n/a').strip()}",
             f"- Requirements: {len(feature['requirements'])}; tasks done {done}/{len(feature['tasks'])}", "",
             "## Traceability", "", *matrix(feature).splitlines()[4:], "", "## Drift findings", ""]
    lines += [f"- **{f['level']}** `{f['rule']}`: {f['message']}" for f in findings if f["level"] != "info"] or ["- None"]
    lines += ["", "## Workflow runs and gates", ""]
    if not runs:
        lines.append("- No workflow run recorded for this feature.")
    for run in runs:
        lines.append(f"- Run `{run['run']}` ({run['workflow']}): **{run['status']}**, {run['created'] or '-'} → {run['updated'] or '-'}")
        for gate in run["gates"]:
            lines.append(f"  - Gate `{gate['gate']}`: {gate['outcome']} ({gate['time']})")
        if run["error"]:
            lines.append(f"  - Error: {run['error']}")
    artifacts = [path.name for path in sorted(pathlib.Path(project, feature["path"]).glob("*")) if path.is_file()]
    lines += ["", "## Artifacts", "", *[f"- `{feature['path']}/{name}`" for name in artifacts]]
    out = project / ".specify" / "trace" / "evidence"
    out.mkdir(parents=True, exist_ok=True)
    target = out / f"{feature['name']}.md"
    target.write_text("\n".join(lines) + "\n", encoding="utf-8")
    return target


def project_root():
    top = git(pathlib.Path.cwd(), "rev-parse", "--show-toplevel")
    return pathlib.Path(top.strip()) if top else pathlib.Path.cwd()


def main(argv=None):
    for stream in (sys.stdout, sys.stderr):
        if hasattr(stream, "reconfigure"):
            stream.reconfigure(encoding="utf-8")
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--project", type=pathlib.Path, help="project root (default: git top level of the current directory)")
    commands = parser.add_subparsers(dest="command", required=True)
    build_parser = commands.add_parser("build")
    build_parser.add_argument("--feature")
    check_parser = commands.add_parser("check")
    check_parser.add_argument("--feature")
    check_parser.add_argument("--base", help="git ref to diff against, e.g. origin/main (CI)")
    check_parser.add_argument("--strict", action="store_true")
    check_parser.add_argument("--json", action="store_true")
    evidence_parser = commands.add_parser("evidence")
    evidence_parser.add_argument("feature")
    args = parser.parse_args(argv)
    project = (args.project or project_root()).resolve()

    if args.command == "build":
        parsed = build(project, args.feature)
        out = write_build(project, parsed)
        print(f"[trace] {len(parsed)} feature(s) -> {out.relative_to(project).as_posix()}/")
        return 0
    if args.command == "check":
        parsed = build(project, args.feature)
        findings = check(project, parsed, args.base, args.strict)
        if args.json:
            print(json.dumps(findings, ensure_ascii=False, indent=2))
        else:
            for finding in findings:
                where = f"[{finding['feature']}] " if finding["feature"] else ""
                print(f"{finding['level'].upper():8} {finding['rule']:24} {where}{finding['message']}")
            errors = sum(f["level"] == "error" for f in findings)
            warnings = sum(f["level"] == "warning" for f in findings)
            print(f"[trace] {len(parsed)} feature(s): {errors} error(s), {warnings} warning(s)")
        return 1 if any(f["level"] == "error" for f in findings) else 0
    parsed = build(project, args.feature)
    findings = check(project, parsed)
    target = evidence(project, parsed, findings)
    print(f"[trace] evidence -> {target.relative_to(project).as_posix()}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
