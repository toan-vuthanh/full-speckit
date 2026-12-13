#!/usr/bin/env python3
"""Profile bundle helper for install.sh and checks/validate-install.sh.

  plan  <starter_root> <profile> <project> [--reinstall]
        Prints the Spec Kit commands that install bundles/<profile> into the project,
        one per line, arguments separated by TAB. Lines starting with '#' are messages.
  check <starter_root> <profile> <project>
        Prints one line per problem with the installed bundle; exit 1 when any.

Mirrors Install-ProfileBundle in install.ps1 and the bundle checks in
validate-install.ps1; keep the three in step.
"""
import json
import os
import re
import shutil
import sys
import tempfile

KINDS = ("extensions", "presets", "workflows", "steps", "bundles")


def scalar(text):
    text = text.split(" #", 1)[0].strip()
    if len(text) >= 2 and text[0] == text[-1] and text[0] in "\"'":
        text = text[1:-1]
    return text


def read_bundle(path):
    """Reads bundle.yml in the layout this starter writes (same rules as Read-BundleManifest)."""
    bundle, components = {}, {kind: [] for kind in KINDS}
    section = kind = current = None
    with open(path, encoding="utf-8-sig") as handle:
        for line in handle:
            line = line.rstrip("\r\n")
            if not line.strip() or line.lstrip().startswith("#"):
                continue
            indent = len(line) - len(line.lstrip())
            if indent == 0:
                match = re.match(r"^([A-Za-z_][\w-]*):", line)
                section, kind, current = (match.group(1) if match else None), None, None
                continue
            if section == "bundle":
                match = re.match(r"^\s{2}([a-z_]+):\s*(.+)$", line)
                if match:
                    bundle[match.group(1)] = scalar(match.group(2))
            elif section == "provides":
                match = re.match(r"^\s{2}([a-z]+):", line)
                if indent == 2 and match:
                    kind, current = match.group(1), None
                    continue
                if kind not in components:
                    continue
                match = re.match(r"^\s*-\s*id:\s*(.+)$", line)
                if match:
                    current = {"id": scalar(match.group(1))}
                    components[kind].append(current)
                    continue
                match = re.match(r"^\s+(version|priority|strategy):\s*(.+)$", line)
                if current is not None and match:
                    current[match.group(1)] = scalar(match.group(2))
    bundle.update(components)
    return bundle


def read_json(path):
    if not os.path.isfile(path):
        return None
    with open(path, encoding="utf-8-sig") as handle:
        return json.load(handle)


def overlay_header(path):
    fields = {}
    with open(path, encoding="utf-8-sig") as handle:
        for line in handle:
            match = re.match(r"^(id|extends|priority|enabled):\s*(.+)$", line.rstrip("\r\n"))
            if match:
                fields[match.group(1)] = scalar(match.group(2))
    return fields


def overlays(bundle_dir):
    directory = os.path.join(bundle_dir, "overlays")
    if not os.path.isdir(directory):
        return []
    return [os.path.join(directory, name) for name in sorted(os.listdir(directory)) if name.endswith(".yml")]


def load(starter_root, profile, project):
    bundle_dir = os.path.join(starter_root, "bundles", profile)
    manifest = os.path.join(bundle_dir, "bundle.yml")
    if not os.path.isfile(manifest):
        raise SystemExit(f"Profile bundle is missing: bundles/{profile}/bundle.yml")
    state = {
        "presets": (read_json(os.path.join(project, ".specify", "presets", ".registry")) or {}).get("presets") or {},
        "workflows": (read_json(os.path.join(project, ".specify", "workflows", "workflow-registry.json")) or {}).get("workflows") or {},
        "bundles": (read_json(os.path.join(project, ".specify", "bundle-records.json")) or {}).get("bundles") or [],
    }
    return bundle_dir, read_bundle(manifest), state


def install_dir_for(starter_root, profile, bundle_dir, bundle, project):
    """Directory to pass to 'specify bundle install'.

    Online-only extensions (extensions.lock.json "onlineOnly") are skipped by offline
    installs; 'specify bundle install --offline' would then refuse the bundle. When any
    is missing from the project, install a temporary copy of the bundle without them.
    Mirrors Install-ProfileBundle in install.ps1.
    """
    lock = read_json(os.path.join(starter_root, "extensions.lock.json")) or {}
    online_only = {entry["id"] for entry in lock.get("extensions", []) if entry.get("onlineOnly")}
    listed = {entry["id"] for entry in bundle["extensions"]}
    skipped = sorted(ext for ext in online_only & listed
                     if not os.path.isfile(os.path.join(project, ".specify", "extensions", ext, "extension.yml")))
    if not skipped:
        return bundle_dir
    # install.sh passes a folder it removes on exit (the copy must outlive this process).
    parent = os.environ.get("FULL_SPECKIT_BUNDLE_TMP") or None
    copy = os.path.join(tempfile.mkdtemp(prefix="full-speckit-bundle-", dir=parent), profile)
    shutil.copytree(bundle_dir, copy)
    manifest = os.path.join(copy, "bundle.yml")
    with open(manifest, encoding="utf-8-sig") as handle:
        text = handle.read()
    for ext in skipped:
        text = re.sub(r"(?m)^[ \t]*-[ \t]*id:[ \t]*[\"']?" + re.escape(ext) + r"[\"']?[ \t]*\r?\n"
                      r"(?:[ \t]+(?:version|priority|strategy):.*\r?\n)*", "", text)
    with open(manifest, "w", encoding="utf-8", newline="") as handle:
        handle.write(text)
    emit(f"# Online-only extensions not installed, left out of the bundle record: {', '.join(skipped)}")
    return copy


def emit(*words):
    print("\t".join(words))


def plan(starter_root, profile, project, reinstall):
    bundle_dir, bundle, state = load(starter_root, profile, project)
    emit(f"# Installing profile bundle '{bundle.get('id')}' v{bundle.get('version')}")
    for preset in bundle["presets"]:
        preset_dir = os.path.join(starter_root, "presets", preset["id"])
        if not os.path.isfile(os.path.join(preset_dir, "preset.yml")):
            raise SystemExit(f"Preset '{preset['id']}' required by bundle '{bundle.get('id')}' is missing from presets/.")
        priority = str(preset.get("priority") or "10")
        installed = state["presets"].get(preset["id"])
        if not installed:
            emit(f"# Installing preset {preset['id']} v{preset.get('version')} (priority {priority})")
            emit("specify", "preset", "add", "--dev", preset_dir, "--priority", priority)
        elif reinstall or installed.get("version") != preset.get("version"):
            emit(f"# Updating preset {preset['id']} {installed.get('version')} -> {preset.get('version')} (priority {priority})")
            emit("specify", "preset", "update", preset["id"], "--dev", preset_dir, "--priority", priority)
        elif str(installed.get("priority")) != priority:
            emit(f"# Setting preset {preset['id']} priority {installed.get('priority')} -> {priority}")
            emit("specify", "preset", "set-priority", preset["id"], priority)
        else:
            emit(f"# Skipping preset {preset['id']} v{preset.get('version')} (already installed)")
    for workflow in bundle["workflows"]:
        workflow_dir = os.path.join(starter_root, "workflows", workflow["id"])
        if os.path.isfile(os.path.join(workflow_dir, "workflow.yml")):  # others are packaged in the CLI
            emit(f"# Installing workflow {workflow['id']} v{workflow.get('version')}")
            emit("specify", "workflow", "add", "--dev", workflow_dir)
    for overlay in overlays(bundle_dir):
        priority = overlay_header(overlay).get("priority") or "10"
        emit(f"# Adding workflow overlay {os.path.splitext(os.path.basename(overlay))[0]} for profile '{profile}' (priority {priority})")
        emit("specify", "workflow", "overlay", "add", overlay, "--priority", priority)
    recorded = next((entry for entry in state["bundles"] if entry.get("bundle_id") == bundle.get("id")), None)
    command = ["specify", "bundle", "install", install_dir_for(starter_root, profile, bundle_dir, bundle, project), "--offline"]
    if reinstall or (recorded and recorded.get("version") != bundle.get("version")):
        command.append("--refresh")
    emit(*command)


def check(starter_root, profile, project):
    bundle_dir, bundle, state = load(starter_root, profile, project)
    problems = []
    for preset in bundle["presets"]:
        entry = state["presets"].get(preset["id"])
        priority = str(preset.get("priority") or "10")
        if not entry:
            problems.append(f"preset missing: {preset['id']}")
        elif entry.get("version") != preset.get("version"):
            problems.append(f"preset {preset['id']} is v{entry.get('version')}, bundle pins v{preset.get('version')}")
        elif str(entry.get("priority")) != priority:
            problems.append(f"preset {preset['id']} has priority {entry.get('priority')}, bundle requires {priority}")
        elif entry.get("enabled") is False:
            problems.append(f"preset disabled: {preset['id']}")
    for workflow in bundle["workflows"]:
        entry = state["workflows"].get(workflow["id"])
        if not entry or not os.path.isfile(os.path.join(project, ".specify", "workflows", workflow["id"], "workflow.yml")):
            problems.append(f"workflow missing: {workflow['id']}")
        elif entry.get("version") != workflow.get("version"):
            problems.append(f"workflow {workflow['id']} is v{entry.get('version')}, bundle pins v{workflow.get('version')}")
    for overlay in overlays(bundle_dir):
        header = overlay_header(overlay)
        relative = f".specify/workflows/overlays/{header.get('extends')}/{header.get('id')}.yml"
        installed = os.path.join(project, *relative.split("/"))
        if not header.get("id") or not header.get("extends") or not os.path.isfile(installed):
            problems.append(f"workflow overlay missing: {relative}")
        elif overlay_header(installed).get("enabled") != "true":
            problems.append(f"workflow overlay disabled: {header.get('id')}")
    recorded = next((entry for entry in state["bundles"] if entry.get("bundle_id") == bundle.get("id")), None)
    if not recorded:
        problems.append(f"bundle not recorded: {bundle.get('id')}")
    elif recorded.get("version") != bundle.get("version"):
        problems.append(f"bundle {bundle.get('id')} recorded as v{recorded.get('version')}, starter ships v{bundle.get('version')}")
    for problem in problems:
        print(problem)
    return 1 if problems else 0


def main(argv):
    if len(argv) < 5 or argv[1] not in ("plan", "check"):
        print(__doc__, file=sys.stderr)
        return 2
    starter_root, profile, project = argv[2], argv[3], argv[4]
    if argv[1] == "plan":
        plan(starter_root, profile, project, "--reinstall" in argv[5:])
        return 0
    return check(starter_root, profile, project)


if __name__ == "__main__":
    sys.exit(main(sys.argv))
