#!/usr/bin/env python3
"""Full Speckit fleet: which projects run which bundle version, and upgrade them.

Run from the starter bundle (the version to roll out):

    python tools/fleet.py scan <dir>... [--depth 3] [--json]
    python tools/fleet.py upgrade <project>... [--offline] [--dry-run]

scan     finds projects with .specify/full-speckit/install.json under the given folders and
         reports version, profile, agent, install time, last workflow run, harness overrides
         and trace errors. Exit code 1 when a project is behind this bundle.
upgrade  re-runs this bundle's installer for each project with the profile and agent recorded
         at install time (-Force, keeps .specify/harness/overrides.json and project files).
"""
import argparse
import json
import os
import pathlib
import re
import shlex
import shutil
import subprocess
import sys

STARTER = pathlib.Path(__file__).resolve().parents[1]
STAMP = pathlib.Path(".specify") / "full-speckit" / "install.json"
SKIP = {".git", "node_modules", ".venv", "venv", "dist", "build", "target", "__pycache__"}


TRACE_TIMEOUT = 120


def version_key(text):
    """Semantic-version order: 4.0.0-rc1 < 4.0.0 < 4.0.1; unreadable versions sort first."""
    match = re.match(r"^\s*v?(\d+)(?:\.(\d+))?(?:\.(\d+))?(?:-([0-9A-Za-z.-]+))?", str(text))
    if not match:
        return (0, 0, 0, 0, ())
    major, minor, patch, pre = match.groups()
    # A pre-release sorts before its release; its identifiers compare numerically when numeric.
    pre_key = tuple((0, int(part), "") if part.isdigit() else (1, 0, part) for part in pre.split(".")) if pre else ()
    return (int(major), int(minor or 0), int(patch or 0), 0 if pre else 1, pre_key)


def find_projects(roots, depth):
    found = []
    for root in roots:
        root = pathlib.Path(root).resolve()
        if (root / STAMP).is_file():
            found.append(root)
            continue
        base_depth = len(root.parts)
        for current, dirs, _ in os.walk(root):
            path = pathlib.Path(current)
            if len(path.parts) - base_depth >= depth:
                dirs[:] = []
            dirs[:] = [d for d in dirs if d not in SKIP and not d.endswith("-worktrees")]
            if (path / STAMP).is_file():
                found.append(path)
                dirs[:] = []
    return sorted(set(found))


def read_json(path):
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return None


def last_line(path):
    try:
        lines = [line for line in path.read_text(encoding="utf-8").splitlines() if line.strip()]
        return json.loads(lines[-1]) if lines else None
    except (OSError, ValueError):
        return None


def trace_errors(project):
    # This bundle's trace.py, never the project's copy: a scan must not run code from the
    # repositories it inspects.
    script = STARTER / "tools" / "trace.py"
    if not (project / "specs").is_dir():
        return None
    try:
        result = subprocess.run([sys.executable, "-I", str(script), "--project", str(project), "check", "--json"],
                                capture_output=True, text=True, encoding="utf-8", timeout=TRACE_TIMEOUT)
        return sum(finding["level"] == "error" for finding in json.loads(result.stdout))
    except (subprocess.TimeoutExpired, ValueError, TypeError, KeyError):
        return None


def describe(project, current):
    stamp = read_json(project / STAMP) or {}
    overrides = read_json(project / ".specify" / "harness" / "overrides.json") or {}
    customized = sorted(key for key, value in overrides.items() if key != "schemaVersion" and value)
    run = last_line(project / ".specify" / "harness" / "logs" / "workflow-runs.jsonl")
    version = stamp.get("version", "?")
    return {
        "project": str(project), "version": version, "profile": stamp.get("profile"), "integration": stamp.get("integration"),
        "installedAt": stamp.get("installedAt"), "outdated": version_key(version) < version_key(current),
        "overrides": customized, "lastWorkflowRun": run.get("time") if run else None, "traceErrors": trace_errors(project),
    }


def command_scan(args):
    current = (STARTER / "VERSION").read_text(encoding="utf-8").strip()
    rows = [describe(project, current) for project in find_projects(args.roots, args.depth)]
    if args.json:
        print(json.dumps({"bundleVersion": current, "projects": rows}, ensure_ascii=False, indent=2))
    else:
        print(f"Bundle {current}: {len(rows)} project(s)")
        print(f"{'VERSION':10} {'PROFILE':24} {'AGENT':8} {'LAST RUN':22} {'TRACE ERR':9} {'OVERRIDES':18} PROJECT")
        for row in rows:
            flag = "*" if row["outdated"] else " "
            errors = "-" if row["traceErrors"] is None else str(row["traceErrors"])
            print(f"{row['version'] + flag:10} {str(row['profile']):24} {str(row['integration']):8} "
                  f"{str(row['lastWorkflowRun'] or '-')[:19]:22} {errors:9} {','.join(row['overrides']) or '-':18} {row['project']}")
        if any(row["outdated"] for row in rows):
            print("* behind this bundle: python tools/fleet.py upgrade <project>")
    return 1 if any(row["outdated"] for row in rows) else 0


def installer_command(project, stamp, offline):
    if os.name == "nt":
        shell = shutil.which("pwsh") or shutil.which("powershell") or "powershell"
        command = [shell, "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(STARTER / "install.ps1"),
                   "-TargetPath", str(project), "-Profile", stamp["profile"], "-Integration", stamp["integration"], "-Force"]
        if stamp.get("skipAgents"):
            command.append("-SkipAgents")
        if stamp.get("skipWorkflows"):
            command.append("-SkipWorkflows")
        if offline:
            command.append("-Offline")
    else:
        command = ["bash", str(STARTER / "install.sh"), "--target", str(project), "--profile", stamp["profile"],
                   "--integration", stamp["integration"], "--force"]
        if stamp.get("skipAgents"):
            command.append("--skip-agents")
        if stamp.get("skipWorkflows"):
            command.append("--skip-workflows")
        if offline:
            command.append("--offline")
    return command


def command_upgrade(args):
    failures = 0
    for project in args.projects:
        project = pathlib.Path(project).resolve()
        stamp = read_json(project / STAMP)
        if not stamp or not stamp.get("profile") or not stamp.get("integration"):
            print(f"[fleet] {project}: no {STAMP.as_posix()}; install it once with install.ps1/install.sh.")
            failures += 1
            continue
        command = installer_command(project, stamp, args.offline)
        print(f"[fleet] {project}: {stamp.get('version')} -> {(STARTER / 'VERSION').read_text(encoding='utf-8').strip()}")
        if args.dry_run:
            print("        " + (subprocess.list2cmdline(command) if os.name == "nt" else shlex.join(command)))
            continue
        if subprocess.run(command).returncode != 0:
            print(f"[fleet] {project}: installer failed")
            failures += 1
    return 1 if failures else 0


def main(argv=None):
    for stream in (sys.stdout, sys.stderr):
        if hasattr(stream, "reconfigure"):
            stream.reconfigure(encoding="utf-8")
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest="command", required=True)
    scan = commands.add_parser("scan")
    scan.add_argument("roots", nargs="+")
    scan.add_argument("--depth", type=int, default=3)
    scan.add_argument("--json", action="store_true")
    upgrade = commands.add_parser("upgrade")
    upgrade.add_argument("projects", nargs="+")
    upgrade.add_argument("--offline", action="store_true")
    upgrade.add_argument("--dry-run", action="store_true")
    args = parser.parse_args(argv)
    return command_scan(args) if args.command == "scan" else command_upgrade(args)


if __name__ == "__main__":
    sys.exit(main())
