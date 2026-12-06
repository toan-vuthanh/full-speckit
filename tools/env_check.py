#!/usr/bin/env python3
"""Full Speckit environment check: problems outside the bundle that stall or break flows.

    env_check.py [--project DIR] [--probe] [--json]

Checks:
  git      the project is inside a git work tree. Spec Kit works on feature branches, and
           third-party hooks that look for the project root (.git) can loop forever without one.
  pyyaml   the Python that Spec Kit's scripts pick (SPECKIT_PYTHON_EXECUTABLE, python3,
           python, py -3) can import yaml; preset template resolution needs it.
  plugins  Claude Code plugin hooks that run before Write/Edit with a timeout above 60 s.
           A hook that hangs then blocks every file write for that long. With --probe each
           such hook is also run once with a fake Write payload and reported if it does not
           finish within 3 s (this executes the plugins' own hook commands).

Exit code: 1 when an error is found (no git work tree), 0 otherwise; warnings do not fail.
"""
import argparse
import json
import os
import pathlib
import re
import shutil
import signal
import subprocess
import sys

SLOW_HOOK_SECONDS = 60
PROBE_SECONDS = 3
WRITE_TOOLS = ("Write", "Edit")


def run(command, cwd=None, timeout=20):
    try:
        return subprocess.run(command, cwd=cwd, capture_output=True, text=True, timeout=timeout,
                              stdin=subprocess.DEVNULL)
    except (OSError, subprocess.TimeoutExpired):
        return None


def check_git(project):
    if shutil.which("git"):
        result = run(["git", "-C", str(project), "rev-parse", "--is-inside-work-tree"])
        if result is not None and result.returncode == 0 and result.stdout.strip() == "true":
            return None
    else:
        # No git executable: accept a repository found by walking up, as git would.
        for folder in (project, *project.parents):
            if (folder / ".git").exists():
                return None
    return ("git", f"{project} is not inside a git work tree. Run: git init "
                   "(Spec Kit needs it for feature branches; some editor hooks hang without it)")


def speckit_python():
    """The interpreter Spec Kit's common.ps1/common.sh would use, as an argument list."""
    override = os.environ.get("SPECKIT_PYTHON_EXECUTABLE") or os.environ.get("SPECKIT_PYTHON")
    if override and shutil.which(override):
        return [override]
    for candidate in (["python3"], ["python"], ["py", "-3"]):
        if not shutil.which(candidate[0]):
            continue
        result = run(candidate + ["--version"])
        if result is not None and "Python 3" in (result.stdout + result.stderr):
            return candidate
    return None


def check_pyyaml():
    python = speckit_python()
    if python is None:
        return ("pyyaml", "No Python 3 found for Spec Kit scripts (python3, python or py -3); "
                          "preset templates fall back to the core templates")
    result = run(python + ["-c", "import yaml"])
    if result is not None and result.returncode == 0:
        return None
    command = " ".join(python)
    hint = f"{command} -m pip install pyyaml"
    path = shutil.which(python[0]) or ""
    if "WindowsApps" in path:
        hint += (f" ('{python[0]}' is the Microsoft Store alias: install Python, or set "
                 "SPECKIT_PYTHON_EXECUTABLE to a python.exe that has PyYAML)")
    return ("pyyaml", f"PyYAML is not importable by '{command}', so preset templates fall back to "
                      f"the core templates. Fix: {hint}")


def claude_home():
    return pathlib.Path(os.environ.get("CLAUDE_CONFIG_DIR") or pathlib.Path.home() / ".claude")


def read_json(path):
    try:
        return json.loads(path.read_text(encoding="utf-8-sig"))
    except (OSError, ValueError):
        return None


def disabled_plugins(project, home):
    """Plugins switched off in user, project or local settings (later files win)."""
    state = {}
    for path in (home / "settings.json", project / ".claude" / "settings.json", project / ".claude" / "settings.local.json"):
        data = read_json(path)
        if isinstance(data, dict) and isinstance(data.get("enabledPlugins"), dict):
            state.update(data["enabledPlugins"])
    return {plugin for plugin, enabled in state.items() if enabled is False}


def plugin_roots(home):
    """(plugin id, install folder) for the newest cached version of every plugin."""
    cache = home / "plugins" / "cache"
    if not cache.is_dir():
        return
    for marketplace in sorted(p for p in cache.iterdir() if p.is_dir()):
        for plugin in sorted(p for p in marketplace.iterdir() if p.is_dir()):
            if (plugin / "hooks").is_dir() or (plugin / ".claude-plugin").is_dir():
                root = plugin
            else:
                versions = [p for p in plugin.iterdir() if p.is_dir()]
                if not versions:
                    continue
                root = max(versions, key=lambda p: p.stat().st_mtime)
            yield f"{plugin.name}@{marketplace.name}", root


def hook_configs(root):
    configs = []
    default = read_json(root / "hooks" / "hooks.json")
    if default:
        configs.append(default)
    manifest = read_json(root / ".claude-plugin" / "plugin.json") or {}
    declared = manifest.get("hooks")
    for item in declared if isinstance(declared, list) else [declared]:
        if isinstance(item, dict):
            configs.append(item)
        elif isinstance(item, str):
            path = (root / item).resolve()
            if path != (root / "hooks" / "hooks.json").resolve():
                data = read_json(path)
                if data:
                    configs.append(data)
    return configs


def matches_write(matcher):
    if matcher in (None, "", "*"):
        return True
    try:
        return any(re.fullmatch(matcher, tool) for tool in WRITE_TOOLS)
    except re.error:
        return any(tool in matcher.split("|") for tool in WRITE_TOOLS)


def write_hooks(root):
    for config in hook_configs(root):
        hooks = config.get("hooks", config) if isinstance(config, dict) else {}
        for entry in hooks.get("PreToolUse", []) if isinstance(hooks, dict) else []:
            if not isinstance(entry, dict) or not matches_write(entry.get("matcher")):
                continue
            for hook in entry.get("hooks", []):
                if isinstance(hook, dict) and hook.get("type", "command") == "command" and hook.get("command"):
                    yield hook


def probe(command, root, project):
    """True when the hook finishes within PROBE_SECONDS for a fake Write payload."""
    command = command.replace("${CLAUDE_PLUGIN_ROOT}", str(root)).replace("${CLAUDE_PROJECT_DIR}", str(project))
    payload = json.dumps({
        "session_id": "full-speckit-env-check", "hook_event_name": "PreToolUse", "cwd": str(project),
        "tool_name": "Write", "tool_input": {"file_path": str(project / ".specify" / "env-check.probe"), "content": ""},
    })
    env = dict(os.environ, CLAUDE_PLUGIN_ROOT=str(root), CLAUDE_PROJECT_DIR=str(project))
    options = {"creationflags": subprocess.CREATE_NEW_PROCESS_GROUP} if os.name == "nt" else {"start_new_session": True}
    try:
        process = subprocess.Popen(command, shell=True, cwd=project, env=env, stdin=subprocess.PIPE,
                                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, text=True, **options)
    except OSError:
        return True
    try:
        process.communicate(payload, timeout=PROBE_SECONDS)
        return True
    except subprocess.TimeoutExpired:
        # Kill the whole tree: the shell's child (node, python...) is the one that hangs.
        if os.name == "nt":
            run(["taskkill", "/T", "/F", "/PID", str(process.pid)])
        else:
            try:
                os.killpg(process.pid, signal.SIGKILL)
            except OSError:
                pass
        process.kill()
        try:
            process.wait(timeout=5)
        except subprocess.TimeoutExpired:
            pass
        return False


def check_plugins(project, do_probe):
    home = claude_home()
    disabled = disabled_plugins(project, home)
    warnings = []
    for plugin_id, root in plugin_roots(home):
        if plugin_id in disabled:
            continue
        for hook in write_hooks(root):
            timeout = hook.get("timeout")
            slow = isinstance(timeout, (int, float)) and timeout > SLOW_HOOK_SECONDS
            # No timeout means Claude Code's default, which is also long: probe those as well.
            if do_probe and (slow or timeout is None):
                if not probe(hook["command"], root, project):
                    limit = f"{timeout:g} s" if timeout is not None else "Claude Code's default"
                    warnings.append(("plugins", f"{plugin_id}: its PreToolUse Write/Edit hook did not finish within {PROBE_SECONDS} s "
                                                f"here (timeout {limit}), so every file write may stall. Disable it for this "
                                                f"project: add \"enabledPlugins\": {{\"{plugin_id}\": false}} to .claude/settings.json"))
                elif slow:
                    warnings.append(("plugins", f"{plugin_id}: its PreToolUse Write/Edit hook finished here, but allows {timeout:g} s; "
                                                f"if it ever hangs every file write stalls that long"))
            elif slow:
                warnings.append(("plugins", f"{plugin_id}: its PreToolUse Write/Edit hook allows {timeout:g} s; if it hangs every file "
                                            f"write stalls that long. Check it with: env_check.py --probe"))
    return warnings


def main():
    parser = argparse.ArgumentParser(description="Check the environment of a Full Speckit project.")
    parser.add_argument("--project", default=".", help="project folder (default: current folder)")
    parser.add_argument("--probe", action="store_true", help="also run Write/Edit hooks of Claude Code plugins once")
    parser.add_argument("--json", action="store_true", help="print the result as JSON")
    args = parser.parse_args()
    project = pathlib.Path(args.project).resolve()

    errors = [item for item in (check_git(project),) if item]
    warnings = [item for item in (check_pyyaml(),) if item] + check_plugins(project, args.probe)

    if args.json:
        print(json.dumps({"errors": [{"check": c, "message": m} for c, m in errors],
                          "warnings": [{"check": c, "message": m} for c, m in warnings]}, indent=2))
    else:
        for check, message in errors:
            print(f"ERROR [{check}] {message}")
        for check, message in warnings:
            print(f"WARN  [{check}] {message}")
        if not errors and not warnings:
            print("OK    environment checks passed")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
