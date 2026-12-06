#!/usr/bin/env bash
set -euo pipefail

starter_root="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=branding/banner.sh
source "$starter_root/branding/banner.sh"
target_path="."
profile="full-governed"
integration="codex"
skip_init=0
force=0
reinstall_extensions=0
switch_integration=0
dry_run=0
offline=0
skip_agents=0
skip_workflows=0
no_banner=0

usage() {
  echo "Usage: ./install.sh [--target PATH] [--profile NAME] [--integration NAME] [--skip-init] [--force] [--reinstall-extensions] [--switch-integration] [--dry-run] [--offline] [--skip-agents] [--skip-workflows] [--no-banner]"
}

run() {
  if [[ "$dry_run" == "1" ]]; then printf 'DRY-RUN: '; printf '%q ' "$@"; printf '\n'; return 0; fi
  "$@"
}

run_quiet() {
  if [[ "$dry_run" == "1" ]]; then run "$@"; return; fi
  local output
  if ! output="$("$@" 2>&1)"; then
    printf '%s\n' "$output" >&2
    return 1
  fi
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --target) target_path="$2"; shift 2 ;;
    --profile) profile="$2"; shift 2 ;;
    --integration) integration="$2"; shift 2 ;;
    --skip-init) skip_init=1; shift ;;
    --force) force=1; shift ;;
    --reinstall-extensions) reinstall_extensions=1; shift ;;
    --switch-integration) switch_integration=1; shift ;;
    --dry-run) dry_run=1; shift ;;
    --offline) offline=1; shift ;;
    --skip-agents) skip_agents=1; shift ;;
    --skip-workflows) skip_workflows=1; shift ;;
    --no-banner) no_banner=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage; exit 2 ;;
  esac
done

case "$integration" in
  claude|copilot|codex) ;;
  *) echo "Unsupported integration: $integration (use claude, copilot, or codex)" >&2; exit 2 ;;
esac

if [[ "$no_banner" == "0" ]]; then
  show_starter_banner "./install.sh" "$(tr -d '\r\n' < "$starter_root/VERSION")"
fi

profile_file="$starter_root/profiles/$profile.txt"
lock_file="$starter_root/extensions.lock.json"
[[ -f "$profile_file" ]] || { echo "Unknown profile: $profile" >&2; exit 2; }
# On macOS /usr/bin/git is a stub until the Xcode Command Line Tools are installed; running it
# pops an install dialog and fails, so treat it as missing.
git_usable() {
  command -v git >/dev/null || return 1
  if [[ "$(uname -s)" == "Darwin" && "$(command -v git)" == "/usr/bin/git" ]]; then
    xcode-select -p >/dev/null 2>&1 || return 1
  fi
}
[[ "$offline" == "1" ]] || git_usable || { echo "git is required (macOS: install the Xcode Command Line Tools with 'xcode-select --install')" >&2; exit 1; }

# Python 3.8+ used by the installer. FULL_SPECKIT_PYTHON (set by bootstrap.sh to the bundled
# interpreter) wins; otherwise python3. On macOS /usr/bin/python3 is a stub that only works once
# the Command Line Tools are installed, so probe it instead of trusting 'command -v'.
python_cmd="${FULL_SPECKIT_PYTHON:-python3}"
if ! "$python_cmd" -c 'import sys; sys.exit(0 if sys.version_info >= (3, 8) else 1)' >/dev/null 2>&1; then
  echo "Python 3.8+ is required ($python_cmd is missing or unusable). On macOS run 'bash bootstrap.sh --offline' or install python3, or set FULL_SPECKIT_PYTHON." >&2
  exit 1
fi
export FULL_SPECKIT_PYTHON="$python_cmd"

# Python on Windows (Git Bash) prints CRLF; strip CR so captured values compare correctly.
# pipefail keeps python's exit status.
py_out() { "$python_cmd" "$@" | tr -d '\r'; }

min_cli_version="$(py_out -c 'import json,sys; print(json.load(open(sys.argv[1],encoding="utf-8"))["specifyCli"]["minimumVersion"])' "$starter_root/prerequisites.lock.json")"
command -v specify >/dev/null || { echo "specify $min_cli_version+ is required" >&2; exit 1; }

"$python_cmd" -c 'import re,subprocess,sys; s=subprocess.check_output(["specify","--version"],text=True); v=tuple(map(int,re.search(r"\d+\.\d+\.\d+",s).group().split("."))); m=tuple(map(int,sys.argv[1].split("."))); sys.exit(0 if v >= m else 1)' "$min_cli_version" || {
  echo "specify $min_cli_version+ is required" >&2; exit 1;
}

mkdir -p "$target_path"
target_path="$(cd "$target_path" && pwd)"

if [[ "$skip_init" == "0" && ! -d "$target_path/.specify" ]]; then
  if [[ -n "$(find "$target_path" -mindepth 1 -maxdepth 1 -print -quit)" && "$force" == "0" ]]; then
    echo "Target is not empty; pass --force to initialize an existing project." >&2; exit 1
  fi
  init_args=(init --here --integration "$integration" --script sh --ignore-agent-tools)
  [[ "$integration" == "copilot" || "$integration" == "codex" ]] && init_args+=(--integration-options=--skills)
  # The non-empty target guard above preserves safety; --force prevents an interactive init prompt.
  init_args+=(--force)
  (cd "$target_path" && run_quiet specify "${init_args[@]}")
fi

# Spec Kit works on feature branches, and editor hooks that look for the project root (.git)
# can hang without one. Runs after 'specify init', whose empty-target guard .git would trip.
if git_usable; then
  if ! git -C "$target_path" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    echo "[Full Speckit] Initializing a git repository in $target_path"
    run git -C "$target_path" init --quiet
  fi
else
  echo "WARNING: git is not installed; $target_path is not a git repository. Install Git, then run 'git init' there." >&2
fi

integration_state="$target_path/.specify/integration.json"
if [[ -f "$integration_state" ]]; then
  current_integration="$(py_out -c 'import json,sys; print(json.load(open(sys.argv[1],encoding="utf-8")).get("default_integration", ""))' "$integration_state")"
  if [[ -n "$current_integration" && "$current_integration" != "$integration" ]]; then
    if [[ "$switch_integration" == "0" ]]; then
      echo "Target uses integration '$current_integration', but '$integration' was requested. Pass --switch-integration to change it." >&2
      exit 1
    fi
    switch_args=(integration switch "$integration" --script sh --force)
    [[ "$integration" == "copilot" || "$integration" == "codex" ]] && switch_args+=(--integration-options=--skills)
    (cd "$target_path" && run specify "${switch_args[@]}")
  fi
fi
# No mapfile: macOS ships bash 3.2.
extension_ids=()
while IFS= read -r extension_line; do
  extension_ids+=("$extension_line")
done < <(grep -vE '^[[:space:]]*(#|$)' "$profile_file" | tr -d '\r')
[[ ${#extension_ids[@]} -gt 0 ]] || { echo "Profile $profile lists no extensions" >&2; exit 1; }
echo "[Full Speckit] Installing profile '$profile' (${#extension_ids[@]} extensions)"

manifest_version() {
  py_out - "$1" <<'PY'
import re
import sys

section = None
with open(sys.argv[1], encoding="utf-8-sig") as manifest:
    for line in manifest:
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        if not line[0].isspace():
            section = line.split(":", 1)[0].strip()
        elif section == "extension":
            match = re.match(r"""^\s+version:\s*["']?([^"'#\s]+)""", line)
            if match:
                print(match.group(1))
                break
PY
}

for extension_id in "${extension_ids[@]}"; do
  metadata=()
  while IFS= read -r metadata_line; do metadata+=("$metadata_line"); done < <(py_out -c 'import json,sys; d=json.load(open(sys.argv[1],encoding="utf-8")); e=next(x for x in d["extensions"] if x["id"]==sys.argv[2]); print(e["version"]); print(e.get("ref","")); print(e.get("repository","")); print(e.get("source","")); print(e.get("mirror","")); print("1" if e.get("bundled") else "0"); print("1" if e.get("onlineOnly") else "0")' "$lock_file" "$extension_id")
  version="${metadata[0]}"; ref="${metadata[1]:-}"; repository="${metadata[2]:-}"; source_dir="${metadata[3]:-}"; mirror_dir="${metadata[4]:-}"; bundled="${metadata[5]:-0}"; online_only="${metadata[6]:-0}"
  manifest="$target_path/.specify/extensions/$extension_id/extension.yml"
  if [[ -f "$manifest" && "$reinstall_extensions" == "0" ]] && grep -Eq "version:[[:space:]]*['\"]?$version['\"]?" "$manifest"; then
    echo "[Full Speckit] Skipping $extension_id v$version"
    continue
  fi
  if [[ "$bundled" == "1" ]]; then
    # Shipped inside the Spec Kit CLI: resolved locally, no network needed.
    echo "[Full Speckit] Installing $extension_id v$version bundled with the Spec Kit CLI"
    (cd "$target_path" && run_quiet specify extension add "$extension_id" --force)
    continue
  fi
  if [[ "$online_only" == "1" && "$offline" == "1" ]]; then
    echo "WARNING: Offline mode: skipping $extension_id (online-only, not redistributed in this bundle). Rerun without --offline to install it from $repository." >&2
    continue
  fi
  clone_path="$(mktemp -d "${TMPDIR:-/tmp}/full-speckit-$extension_id-XXXXXX")"
  trap 'rm -rf -- "$clone_path"' EXIT
  if [[ -n "$source_dir" ]]; then
    [[ -f "$starter_root/$source_dir/extension.yml" ]] || { echo "Vendored source for '$extension_id' is missing: $source_dir" >&2; exit 1; }
    vendored_version="$(manifest_version "$starter_root/$source_dir/extension.yml")"
    [[ "$vendored_version" == "$version" ]] || { echo "Vendored source for '$extension_id' declares version $vendored_version, but extensions.lock.json pins $version." >&2; exit 1; }
    echo "[Full Speckit] Installing $extension_id v$version from vendored source $source_dir"
    run cp -R "$starter_root/$source_dir/." "$clone_path/"
  else
    use_mirror=0
    if [[ -n "$mirror_dir" && -f "$starter_root/$mirror_dir/extension.yml" ]]; then
      mirror_version="$(manifest_version "$starter_root/$mirror_dir/extension.yml")"
      if [[ "$mirror_version" == "$version" ]]; then
        use_mirror=1
      elif [[ "$offline" == "1" ]]; then
        echo "Offline mirror $mirror_dir holds $extension_id v$mirror_version, but extensions.lock.json pins v$version. Refresh it with build-offline-bundle.ps1 -RefreshMirrors." >&2; exit 1
      else
        echo "WARNING: Offline mirror $mirror_dir holds $extension_id v$mirror_version, but extensions.lock.json pins v$version. Installing from the pinned Git tag instead." >&2
      fi
    fi
    if [[ "$use_mirror" == "1" ]]; then
      echo "[Full Speckit] Installing $extension_id v$version from offline mirror $mirror_dir"
      run cp -R "$starter_root/$mirror_dir/." "$clone_path/"
    elif [[ "$offline" == "1" ]]; then
      echo "Offline mode: no vendored source or matching mirror for '$extension_id'. Restore vendor/mirror or install online." >&2; exit 1
    else
      echo "[Full Speckit] Installing $extension_id v$version from pinned Git tag $ref"
      run git -c advice.detachedHead=false clone --depth 1 --branch "$ref" "$repository" "$clone_path"
    fi
    if [[ "$dry_run" == "0" ]]; then
      if [[ "$extension_id" == "pr-bridge" ]]; then
        sed -i.bak -E '/^[[:space:]]*(- name|command):/ s/speckit\.pr\./speckit.pr-bridge./g' "$clone_path/extension.yml"
        rm -f -- "$clone_path/extension.yml.bak"
      elif [[ "$extension_id" == "ci-guard" ]]; then
        sed -i.bak -E '/^[[:space:]]*(- name|command):/ s/speckit\.ci\./speckit.ci-guard./g' "$clone_path/extension.yml"
        rm -f -- "$clone_path/extension.yml.bak"
      fi
    fi
  fi
  [[ "$dry_run" == "1" ]] || rm -rf -- "$clone_path/.git"
  (cd "$target_path" && run_quiet specify extension add "$clone_path" --dev --force)
  rm -rf -- "$clone_path"
  trap - EXIT
done

nested_roadmap="$target_path/.specify/extensions/roadmap/.specify"
[[ ! -d "$nested_roadmap" ]] || rm -rf -- "$nested_roadmap"
if [[ -d "$target_path/.specify/extensions/roadmap" ]]; then
  cp -f "$starter_root/configs/roadmap-config.yml" "$target_path/.specify/extensions/roadmap/roadmap-config.yml"
fi

# Profile bundle (preset, workflows, overlay) after extensions: overlays dispatch extension
# commands. lib/profile_bundle.py prints the commands, TAB-separated; '#' lines are messages.
if [[ "$skip_workflows" == "0" ]]; then
  plan_args=(plan "$starter_root" "$profile" "$target_path")
  [[ "$reinstall_extensions" == "1" ]] && plan_args+=(--reinstall)
  bundle_plan="$(py_out "$starter_root/lib/profile_bundle.py" "${plan_args[@]}")"
  while IFS=$'\t' read -r -a step; do
    [[ ${#step[@]} -gt 0 ]] || continue
    if [[ "${step[0]}" == \#* ]]; then echo "[Full Speckit] ${step[0]#\# }"; continue; fi
    (cd "$target_path" && run_quiet "${step[@]}")
  done <<< "$bundle_plan"
fi

if [[ "$skip_agents" == "0" ]]; then
  agent_args=(--target "$target_path" --profile "$profile" --integration "$integration")
  [[ "$dry_run" == "1" ]] && agent_args+=(--dry-run)
  "$python_cmd" "$starter_root/agents/install_agents.py" "${agent_args[@]}"
fi

# Lifecycle tools (trace, ops, env_check), project memory and the install stamp read by tools/fleet.py.
if [[ "$dry_run" == "0" ]]; then
  echo "[Full Speckit] Installing lifecycle tools"
  mkdir -p "$target_path/.specify/full-speckit" "$target_path/.specify/memory"
  cp -f "$starter_root/tools/trace.py" "$starter_root/tools/ops.py" "$starter_root/tools/env_check.py" "$target_path/.specify/full-speckit/"
  if [[ ! -f "$target_path/.specify/memory/project-memory.md" ]]; then
    cp "$starter_root/tools/templates/project-memory.md" "$target_path/.specify/memory/project-memory.md"
  fi
  bool() { [[ "$1" == "1" ]] && echo true || echo false; }
  printf '{\n  "bundle": "full-speckit",\n  "version": "%s",\n  "profile": "%s",\n  "integration": "%s",\n  "skipAgents": %s,\n  "skipWorkflows": %s,\n  "installedAt": "%s"\n}\n' \
    "$(tr -d '\r\n' < "$starter_root/VERSION")" "$profile" "$integration" "$(bool "$skip_agents")" "$(bool "$skip_workflows")" \
    "$(date -u +%Y-%m-%dT%H:%M:%SZ)" > "$target_path/.specify/full-speckit/install.json"
fi

if [[ "$dry_run" == "0" ]]; then
  agents_mode="agents"
  [[ "$skip_agents" == "1" ]] && agents_mode="skip-agents"
  # Run through bash: zip archives built on Windows drop the executable bit.
  workflows_mode="workflows"
  [[ "$skip_workflows" == "1" ]] && workflows_mode="skip-workflows"
  bash "$starter_root/checks/validate-install.sh" "$target_path" "$profile" "$integration" "$agents_mode" "$workflows_mode"
fi
echo "Full Speckit Starter - Multi Agent installed: $target_path ($profile)"
if [[ "$skip_workflows" == "0" ]]; then
  if [[ "$skip_agents" == "1" ]]; then
    echo "Workflow: specify workflow run full-speckit-delivery -i spec=\"<feature>\" (see docs/WORKFLOW.md)"
  else
    echo "Workflow: commit .specify and the agent folders, then: python3 .specify/harness/run_workflow.py run \"<feature>\" (see docs/WORKFLOW.md)"
  fi
fi


