#!/usr/bin/env bash
# Full Speckit demo: installs the starter into a copy of examples/room-booking and replays the
# delivery flow stage by stage, with the same checks a real run uses. Needs git, python3 and the
# Spec Kit CLI ('specify'); --offline (default) uses only what ships in vendor/.
# Usage: bash examples/run-demo.sh [--online] [--profile NAME] [--integration NAME] [--dir PATH]
set -euo pipefail

starter_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
example="$starter_root/examples/room-booking"
mode="--offline"; profile="full-governed"; integration="claude"; demo_dir=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --online) mode=""; shift ;;
    --profile) profile="$2"; shift 2 ;;
    --integration) integration="$2"; shift 2 ;;
    --dir) demo_dir="$2"; shift 2 ;;
    -h|--help) sed -n 2,5p "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Unknown argument: $1" >&2; exit 2 ;;
  esac
done
python_cmd="${FULL_SPECKIT_PYTHON:-python3}"
for tool in git "$python_cmd" specify; do
  command -v "$tool" >/dev/null || { echo "Missing '$tool' (run bootstrap.sh first)." >&2; exit 1; }
done

if [[ -t 1 || -n "${DEMO_COLOR:-}" ]]; then bold=$'\e[1m'; cyan=$'\e[36m'; green=$'\e[32m'; yellow=$'\e[33m'; red=$'\e[31m'; dim=$'\e[2m'; off=$'\e[0m'
else bold=""; cyan=""; green=""; yellow=""; red=""; dim=""; off=""; fi
section() { printf '\n%s== %s ==%s\n' "$bold$cyan" "$1" "$off"; }
say() { printf '%s\n' "$1"; }
cmd() { printf '%s$ %s%s\n' "$green" "$*" "$off"; }
gate() { printf '%s[gate] %s: the run pauses for human review -> approve%s\n' "$yellow" "$1" "$off"; }

[[ -n "$demo_dir" ]] || demo_dir="$(mktemp -d "${TMPDIR:-/tmp}/full-speckit-demo-XXXXXX")"
mkdir -p "$demo_dir"
[[ -z "$(ls -A "$demo_dir")" ]] || { echo "Demo directory is not empty: $demo_dir" >&2; exit 1; }
project="$demo_dir/room-booking"
mkdir -p "$project"
cd "$project"
git init -q
git config user.name "Full Speckit Demo"
git config user.email "demo@example.invalid"
git config core.safecrlf false
git config core.autocrlf false
git commit -q --allow-empty -m "Initial commit"

section "1. Install Full Speckit (${mode:-online}, profile $profile, $integration)"
cmd "bash install.sh --target . --profile $profile --integration $integration --force ${mode}"
install_log="$demo_dir/install.log"
started=$SECONDS
# shellcheck disable=SC2086
if ! bash "$starter_root/install.sh" --target "$project" --profile "$profile" --integration "$integration" \
    --force --no-banner $mode >"$install_log" 2>&1; then
  cat "$install_log" >&2; exit 1
fi
installed="$(ls "$project/.specify/extensions" | grep -cv '^\.' || true)"
skipped="$(sed -n 's/^WARNING: Offline mode: skipping \([^ ]*\) .*/\1/p' "$install_log" | paste -sd, - | sed 's/,/, /g')"
[[ -z "$skipped" ]] || say "${yellow}skipped (online-only, not redistributed): $skipped${off}"
case "$integration" in
  claude) agents_dir=".claude/agents"; skills_dir=".claude/skills" ;;
  copilot) agents_dir=".github/agents"; skills_dir=".github/skills" ;;
  *) agents_dir=".codex/agents"; skills_dir=".agents/skills" ;;
esac
count_in() { ls "$project/$1" 2>/dev/null | wc -l | tr -d ' '; }
say "${green}installed in $((SECONDS - started))s:${off} $installed extensions, $(count_in "$agents_dir") agents, $(count_in "$skills_dir") skills"
git add -A && git commit -q -m "chore: install Full Speckit ($profile)"

checker=".specify/workflows/full-speckit-delivery/check_artifacts.py"
export SPECIFY_FEATURE_DIRECTORY="specs/001-room-booking"
replay() {  # replays one line of .demo/commits.tsv: copies its paths, commits with its message
  local message="$1" paths="$2" path
  for path in $paths; do
    local source="${path%@open}"
    mkdir -p "$(dirname "$source")"
    rm -rf "$source"
    cp -R "$example/$source" "$source"
    # '@open': commit tasks.md as generated, before implementation ticks the boxes.
    [[ "$path" == *@open ]] && sed -i.bak -E 's/^- \[x\]/- [ ]/' "$source" && rm -f "$source.bak"
    git add -- "$source"
  done
  git commit -q -m "$message"
  printf '  %scommit%s %s\n' "$dim" "$off" "$message"
}
stage_check() { cmd "python3 $checker $1"; "$python_cmd" "$checker" "$1"; }

section "2. Deliver feature 001 through the gated workflow (replayed)"
lines=()
while IFS= read -r line; do lines+=("$line"); done < "$example/.demo/commits.tsv"
step() { local index="$1"; replay "${lines[$index]%%$'\t'*}" "${lines[$index]#*$'\t'}"; }
say "${bold}specify${off}"; step 0; stage_check spec; gate review-spec
say "${bold}plan${off}";    step 1; stage_check plan; gate review-plan
say "${bold}tasks + analyze${off}"; step 2; stage_check tasks; gate review-tasks
say "${bold}implement${off}"
for index in 3 4 5 6 7 8; do step "$index"; done
stage_check implement; gate review-quality

section "3. Tests"
cmd "python3 -m unittest discover -s tests"
PYTHONDONTWRITEBYTECODE=1 PYTHONPATH="src:tests" "$python_cmd" -m unittest discover -s tests 2>&1 | tail -3 | sed '/^$/d'

section "4. Traceability: requirement -> task -> test -> commit"
trace=".specify/full-speckit/trace.py"
cmd "python3 $trace check --strict"
"$python_cmd" "$trace" check --strict
cmd "python3 $trace build"
"$python_cmd" "$trace" build >/dev/null
# Summary of .specify/trace/trace.json (the full matrix is in .specify/trace/001-room-booking.md).
"$python_cmd" - <<'PY'
import json
feature = json.load(open(".specify/trace/trace.json", encoding="utf-8"))["features"][0]
tasks = {task["id"]: task for task in feature["tasks"]}
print(f"  {'Req':<8}{'Tasks':<31}{'Done':<6}{'Commits':<9}Tests")
for req in feature["requirements"]:
    if req["id"].startswith("SC-"):
        continue
    linked = [tasks[task_id] for task_id in req["tasks"]]
    done = f"{sum(task['done'] for task in linked)}/{len(linked)}"
    commits = len({sha for task in linked for sha in task["commits"]})
    tests = ", ".join(path.rsplit("/", 1)[-1] for path in req["tests"])
    print(f"  {req['id']:<8}{', '.join(req['tasks']):<31}{done:<6}{commits:<9}{tests}")
PY
cmd "python3 $trace evidence 001-room-booking"
"$python_cmd" "$trace" evidence 001-room-booking

section "5. Drift: a requirement nobody planned"
say "Someone adds FR-007 to spec.md without updating tasks.md:"
printf -- '- **FR-007**: System MUST email a reminder 10 minutes before a booking starts.\n' \
  | tee -a specs/001-room-booking/spec.md | sed "s/^/  $dim/; s/\$/$off/"
cmd "python3 $trace check --strict"
if "$python_cmd" "$trace" check --strict; then
  say "${red}expected the check to fail${off}"; exit 1
else
  say "${red}exit 1: CI blocks this pull request until FR-007 has a task and a test${off}"
fi
git checkout -q -- specs/001-room-booking/spec.md

section "Done"
say "Demo project: $project"
say "Evidence:     $project/.specify/trace/evidence/001-room-booking.md"
