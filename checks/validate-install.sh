#!/usr/bin/env bash
set -euo pipefail
target_path="${1:-.}"
profile="${2:-full-governed}"
integration="${3:-codex}"
agents_mode="${4:-agents}"
workflows_mode="${5:-workflows}"
starter_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
profile_file="$starter_root/profiles/$profile.txt"
python_cmd="${FULL_SPECKIT_PYTHON:-python3}"

[[ -d "$target_path/.specify" ]] || { echo "Validation failed: .specify is missing" >&2; exit 1; }
failures=0
count=0
skipped=0
git_missing=0
command -v git >/dev/null || git_missing=1
# macOS: /usr/bin/git is only a stub until the Xcode Command Line Tools are installed.
if [[ "$git_missing" == "0" && "$(uname -s)" == "Darwin" && "$(command -v git)" == "/usr/bin/git" ]]; then
  xcode-select -p >/dev/null 2>&1 || git_missing=1
fi
if [[ "$git_missing" == "1" ]]; then
  echo "Validation failed: git is not installed (Spec Kit needs a git repository)" >&2
  failures=$((failures + 1))
elif ! git -C "$target_path" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  echo "Validation failed: project is not a git repository (run 'git init' in $target_path)" >&2
  failures=$((failures + 1))
fi
# Online-only extensions are skipped by offline installs: report them, do not fail.
online_only_ids=" $("$python_cmd" -c 'import json,sys; print(" ".join(e["id"] for e in json.load(open(sys.argv[1],encoding="utf-8"))["extensions"] if e.get("onlineOnly")))' "$starter_root/extensions.lock.json" | tr -d '\r') "
while IFS= read -r extension_id; do
  extension_id="${extension_id%$'\r'}"
  [[ -n "$extension_id" && "$extension_id" != \#* ]] || continue
  count=$((count + 1))
  if [[ ! -f "$target_path/.specify/extensions/$extension_id/extension.yml" ]]; then
    if [[ "$online_only_ids" == *" $extension_id "* ]]; then
      skipped=$((skipped + 1))
      echo "WARNING: online-only extension not installed (expected after an offline install): $extension_id" >&2
    else
      echo "Validation failed: extension missing: $extension_id" >&2
      failures=$((failures + 1))
    fi
  fi
done < "$profile_file"

case "$integration" in
  claude) skills_path=".claude/skills" ;;
  copilot) skills_path=".github/skills" ;;
  codex) skills_path=".agents/skills" ;;
  *) echo "Validation failed: unsupported integration: $integration" >&2; exit 2 ;;
esac
[[ -d "$target_path/$skills_path" ]] || { echo "Validation failed: skills directory missing: $skills_path" >&2; failures=$((failures + 1)); }
if [[ -d "$target_path/$skills_path" ]]; then
  [[ -f "$target_path/$skills_path/speckit-specify/SKILL.md" ]] || { echo "Validation failed: speckit-specify is missing" >&2; failures=$((failures + 1)); }
  # Agents call extension skills by exact name; every pinned skill must exist.
  missing_skills="$("$python_cmd" - "$starter_root/extensions.lock.json" "$profile_file" "$target_path/$skills_path" "$target_path" <<'PY' | tr -d '\r'
import json
import os
import sys

lock = {entry["id"]: entry for entry in json.load(open(sys.argv[1], encoding="utf-8"))["extensions"]}
with open(sys.argv[2], encoding="utf-8") as profile:
    ids = [line.strip() for line in profile if line.strip() and not line.strip().startswith("#")]
for extension_id in ids:
    entry = lock.get(extension_id, {})
    if entry.get("onlineOnly") and not os.path.isdir(os.path.join(sys.argv[4], ".specify", "extensions", extension_id)):
        continue  # skipped by an offline install; reported above
    for skill in entry.get("skills", []):
        if not os.path.isfile(os.path.join(sys.argv[3], skill, "SKILL.md")):
            print(f"{extension_id}: {skill}")
PY
)"
  if [[ -n "$missing_skills" ]]; then
    while IFS= read -r missing_skill; do
      echo "Validation failed: skill missing for extension $missing_skill" >&2
      failures=$((failures + 1))
    done <<< "$missing_skills"
  fi
fi
if [[ "$agents_mode" != "skip-agents" ]]; then
  case "$integration" in
    claude) agents_path=".claude/agents"; agent_suffix=".md" ;;
    copilot) agents_path=".github/agents"; agent_suffix=".agent.md" ;;
    codex) agents_path=".codex/agents"; agent_suffix=".toml" ;;
  esac
  while IFS= read -r agent_id; do
    agent_id="${agent_id%$'\r'}"
    [[ -n "$agent_id" && "$agent_id" != \#* ]] || continue
    if [[ ! -f "$target_path/$agents_path/$agent_id$agent_suffix" ]]; then
      echo "Validation failed: agent missing: $agents_path/$agent_id$agent_suffix" >&2
      failures=$((failures + 1))
    fi
  done < "$starter_root/agents/profiles/$profile.txt"
  for harness_file in .specify/harness/effective.json .specify/harness/hooks/harness_hook.py .specify/harness/hooks/run-hook.sh .specify/harness/run_workflow.py .specify/harness/workflow-claude-settings.json; do
    if [[ ! -f "$target_path/$harness_file" ]]; then
      echo "Validation failed: harness file missing: $harness_file" >&2
      failures=$((failures + 1))
    fi
  done
fi
for lifecycle_file in .specify/full-speckit/trace.py .specify/full-speckit/ops.py .specify/full-speckit/env_check.py .specify/full-speckit/install.json .specify/memory/project-memory.md; do
  if [[ ! -f "$target_path/$lifecycle_file" ]]; then
    echo "Validation failed: lifecycle file missing: $lifecycle_file" >&2
    failures=$((failures + 1))
  fi
done
if [[ -f "$target_path/.specify/full-speckit/install.json" ]] && ! grep -q "\"version\": \"$(tr -d '\r\n' < "$starter_root/VERSION")\"" "$target_path/.specify/full-speckit/install.json"; then
  echo "Validation failed: install stamp does not match bundle version" >&2
  failures=$((failures + 1))
fi
if [[ "$workflows_mode" != "skip-workflows" ]]; then
  # Preset, workflows, overlay and bundle record of bundles/<profile>.
  if ! bundle_problems="$("$python_cmd" "$starter_root/lib/profile_bundle.py" check "$starter_root" "$profile" "$target_path" | tr -d '\r')"; then
    while IFS= read -r problem; do
      [[ -n "$problem" ]] || continue
      echo "Validation failed: $problem" >&2
      failures=$((failures + 1))
    done <<< "$bundle_problems"
    [[ -n "$bundle_problems" ]] || failures=$((failures + 1))
  fi
fi
[[ "$failures" == "0" ]] || exit 1
(cd "$target_path" && specify extension list >/dev/null && specify integration status --json >/dev/null)
# Environment warnings (PyYAML for Spec Kit templates, slow Write/Edit hooks of Claude Code plugins).
# They do not fail validation: the bundle is installed, the machine needs attention.
if [[ -f "$target_path/.specify/full-speckit/env_check.py" ]]; then
  { "$python_cmd" "$target_path/.specify/full-speckit/env_check.py" --project "$target_path" 2>/dev/null || true; } | tr -d '\r' | grep '^WARN' >&2 || true
fi
if [[ "$skipped" -gt 0 ]]; then
  echo "Full Speckit validation passed: $((count - skipped)) of $count extensions required by '$profile' are present ($skipped online-only skipped)."
else
  echo "Full Speckit validation passed: $count extensions required by '$profile' are present."
fi


