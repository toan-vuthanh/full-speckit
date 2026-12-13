#!/usr/bin/env python3
"""Remove what the Full Speckit installer added to a project (stdlib only).

Removed: agent files carrying the Full Speckit marker, .specify/harness (except
overrides.json, unless --purge), .specify/full-speckit, and the permission rules the
installer added to .claude/settings.json.

Kept: specs/, .specify/memory, and everything Spec Kit itself manages (.specify/extensions,
templates, workflows, presets). Their removal commands are printed at the end.
"""
import argparse
import json
import pathlib
import shutil
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "agents"))
import install_agents  # noqa: E402  (shared constants: marker, agent folders)


def say(dry_run, message):
    print(("DRY-RUN: " if dry_run else "") + message)


def remove_path(path, project, dry_run):
    if not path.exists() and not path.is_symlink():
        return
    say(dry_run, f"remove {path.relative_to(project).as_posix()}")
    if dry_run:
        return
    if path.is_dir() and not path.is_symlink():
        shutil.rmtree(path)
    else:
        path.unlink()


def managed_agent_files(project):
    for settings in install_agents.SETTINGS.values():
        folder = project / settings["directory"]
        if not folder.is_dir():
            continue
        for path in sorted(folder.glob(f"*{settings['suffix']}")):
            try:
                if install_agents.MANAGED_MARKER in path.read_text(encoding="utf-8"):
                    yield path
            except (OSError, UnicodeDecodeError):
                continue


def managed_deny_rules(project):
    effective = project / ".specify" / "harness" / "effective.json"
    try:
        data = json.loads(effective.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return []
    if data.get("integration") != "claude":
        return []
    rules = (data.get("runtime") or {}).get("claudeSessionDeny") or []
    return [rule for rule in rules if isinstance(rule, str)]


def remove_settings_rules(project, rules, dry_run):
    path = project / ".claude" / "settings.json"
    if not rules or not path.is_file():
        return
    try:
        settings = json.loads(path.read_text(encoding="utf-8"))
        deny = settings["permissions"]["deny"]
    except (OSError, ValueError, KeyError, TypeError):
        print(f"WARNING: could not read permissions.deny from {path}; remove the Full Speckit rules by hand.", file=sys.stderr)
        return
    if not isinstance(deny, list):
        return
    kept = [rule for rule in deny if rule not in rules]
    if kept == deny:
        return
    say(dry_run, f"remove {len(deny) - len(kept)} Full Speckit rules from .claude/settings.json permissions.deny")
    if dry_run:
        return
    settings["permissions"]["deny"] = kept
    if not kept:
        del settings["permissions"]["deny"]
        if not settings["permissions"]:
            del settings["permissions"]
    install_agents.write_file(path, json.dumps(settings, ensure_ascii=False, indent=2) + "\n", False, "")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("project")
    parser.add_argument("--purge", action="store_true", help="also remove .specify/harness/overrides.json")
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()

    project = pathlib.Path(args.project).resolve()
    stamp = project / ".specify" / "full-speckit" / "install.json"
    harness = project / ".specify" / "harness"
    if not stamp.is_file() and not (harness / "effective.json").is_file():
        sys.exit(f"{project} has no Full Speckit install (.specify/full-speckit/install.json is missing).")

    # Settings first: the rule list comes from effective.json, removed with the harness below.
    remove_settings_rules(project, managed_deny_rules(project), args.dry_run)
    for path in managed_agent_files(project):
        remove_path(path, project, args.dry_run)
    if harness.is_dir():
        overrides = harness / "overrides.json"
        for path in sorted(harness.iterdir()):
            if path == overrides and not args.purge:
                continue
            remove_path(path, project, args.dry_run)
        if args.purge or not overrides.exists():
            remove_path(harness, project, args.dry_run)
        else:
            say(args.dry_run, "keep .specify/harness/overrides.json (your policy overrides; --purge removes it)")
    remove_path(project / ".specify" / "full-speckit", project, args.dry_run)

    extensions = project / ".specify" / "extensions"
    installed = sorted(p.name for p in extensions.iterdir() if (p / "extension.yml").is_file()) if extensions.is_dir() else []
    print("Full Speckit files removed." if not args.dry_run else "Dry run completed; nothing was changed.")
    print("Kept: specs/, .specify/memory and the Spec Kit setup (.specify/templates, workflows, presets, extensions).")
    if installed:
        print("To remove the extensions too: " + "; ".join(f"specify extension remove {name}" for name in installed))
    print("Codex: MCP servers registered with 'codex mcp add' are global; remove them with 'codex mcp remove <name>'.")


if __name__ == "__main__":
    main()
