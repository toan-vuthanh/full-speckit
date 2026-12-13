#!/usr/bin/env bash
# Undo what bootstrap.sh set up on this Mac, and optionally what install.sh added to a project.
#
# Default (machine): the bundled Python in ~/.local/share/full-speckit, the ~/.local/bin/python3
# link to it, the Spec Kit CLI when it runs on that Python, and the SPECKIT_PYTHON_EXECUTABLE
# line bootstrap.sh added to ~/.zshrc / ~/.bash_profile.
# --uv also removes ~/.local/bin/uv and uvx and the PATH line (only if Full Speckit put them
# there: bootstrap.sh copies uv only when none was installed).
# --specify-cli always uninstalls the Spec Kit CLI uv tool.
# --project DIR removes the Full Speckit files from that project (see lib/remove_project.py).
set -euo pipefail

starter_root="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
dry_run=0
remove_uv=0
remove_cli=0
machine=1
project=""
purge=0

usage() {
  sed -n '2,10p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
  echo "Usage: bash uninstall.sh [--dry-run] [--uv] [--specify-cli] [--project DIR [--purge] [--project-only]]"
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run) dry_run=1; shift ;;
    --uv) remove_uv=1; shift ;;
    --specify-cli) remove_cli=1; shift ;;
    --project) [[ $# -ge 2 && "$2" != --* ]] || { echo "--project needs a folder" >&2; exit 2; }; project="$2"; shift 2 ;;
    --project-only) machine=0; shift ;;
    --purge) purge=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done
[[ "$machine" == "1" || -n "$project" ]] || { echo "--project-only needs --project DIR" >&2; exit 2; }

run() {
  if [[ "$dry_run" == "1" ]]; then echo "DRY-RUN: $*"; else "$@"; fi
}

if [[ -n "$project" ]]; then
  python_cmd="${FULL_SPECKIT_PYTHON:-python3}"
  project_args=("$project")
  [[ "$purge" == "1" ]] && project_args+=(--purge)
  [[ "$dry_run" == "1" ]] && project_args+=(--dry-run)
  "$python_cmd" "$starter_root/lib/remove_project.py" "${project_args[@]}"
fi
[[ "$machine" == "1" ]] || exit 0

local_bin="$HOME/.local/bin"
share="$HOME/.local/share/full-speckit"

# Spec Kit CLI: its uv tool venv points at the bundled Python, so it goes with it.
uv_cmd="$(command -v uv || true)"
[[ -n "$uv_cmd" ]] || { [[ -x "$local_bin/uv" ]] && uv_cmd="$local_bin/uv"; }
if [[ -n "$uv_cmd" ]]; then
  tool_dir="$("$uv_cmd" tool dir 2>/dev/null || true)"
  cfg="$tool_dir/specify-cli/pyvenv.cfg"
  if [[ "$remove_cli" == "1" ]] || { [[ -f "$cfg" ]] && grep -qF "$share/" "$cfg"; }; then
    if [[ -d "$tool_dir/specify-cli" ]]; then
      echo "Uninstalling the Spec Kit CLI (uv tool specify-cli)"
      run "$uv_cmd" tool uninstall specify-cli
    fi
  fi
fi

# python3 link created by bootstrap.sh (only when it points into our folder).
if [[ -L "$local_bin/python3" && "$(readlink "$local_bin/python3")" == "$share/"* ]]; then
  echo "Removing $local_bin/python3 (link to the bundled Python)"
  run rm -f -- "$local_bin/python3"
fi

if [[ -d "$share" ]]; then
  echo "Removing $share"
  run rm -rf -- "$share"
fi

if [[ "$remove_uv" == "1" ]]; then
  for tool in uv uvx; do
    if [[ -f "$local_bin/$tool" ]]; then
      echo "Removing $local_bin/$tool"
      run rm -f -- "$local_bin/$tool"
    fi
  done
fi

# Shell start-up files: only the lines bootstrap.sh wrote, after its marker comment.
marker='# Added by Full Speckit bootstrap'
for rc in "$HOME/.zshrc" "$HOME/.bash_profile"; do
  [[ -f "$rc" ]] && grep -qF "$marker" "$rc" || continue
  tmp="$(mktemp "${TMPDIR:-/tmp}/full-speckit-rc-XXXXXX")"
  REMOVE_UV="$remove_uv" awk -v marker="$marker" '
    $0 == marker { in_block = 1; held = $0; next }
    in_block && /^export SPECKIT_PYTHON_EXECUTABLE=/ { next }
    in_block && $0 == "export PATH=\"$HOME/.local/bin:$PATH\"" {
      if (ENVIRON["REMOVE_UV"] == "1") next
      if (held != "") { print held; held = "" }
      print; next
    }
    { held = ""; in_block = 0; print }
  ' "$rc" > "$tmp"
  if cmp -s "$rc" "$tmp"; then
    rm -f -- "$tmp"
    continue
  fi
  echo "Removing Full Speckit lines from $rc (backup: $rc.full-speckit.bak)"
  if [[ "$dry_run" == "1" ]]; then
    diff "$rc" "$tmp" | sed 's/^/DRY-RUN:   /' || true
    rm -f -- "$tmp"
  else
    cp -p "$rc" "$rc.full-speckit.bak"
    cat "$tmp" > "$rc"
    rm -f -- "$tmp"
  fi
done

if [[ "$dry_run" == "1" ]]; then
  echo "Dry run completed; nothing was changed."
else
  echo "Full Speckit was removed from this machine. Open a new terminal to pick up the shell changes."
fi
[[ "$remove_uv" == "1" ]] || echo "uv was kept (it may be used by other tools); rerun with --uv to remove ~/.local/bin/uv and uvx."
