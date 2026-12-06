#!/bin/sh
# Full Speckit: runs harness_hook.py with Python 3.8+ on Windows (Git Bash), macOS
# and Linux. Claude Code agent hooks call this file through "sh".
# Fast path: exec an interpreter that is known to be real (py -3 on Windows,
# python3 elsewhere). Slow path, only when just ambiguous "python"/"python3"
# commands exist (for example Microsoft Store aliases): buffer the payload and try
# each until one returns a verdict, 0 to allow or 2 to block.
hook="${0%/*}/harness_hook.py"
arguments="$*"

finish_without_verdict() {
  echo "Harness: $1" >&2
  case " $arguments " in
    *" --fail-closed "*) exit 2 ;;
  esac
  exit 0
}

[ -f "$hook" ] || finish_without_verdict "thiếu $hook; chạy lại installer."

run_now() {
  # shellcheck disable=SC2086
  command -v "$1" >/dev/null 2>&1 && exec "$@" "$hook" $arguments
}

if [ -n "${FULL_SPECKIT_HOOK_PYTHON:-}" ]; then
  # shellcheck disable=SC2086
  run_now $FULL_SPECKIT_HOOK_PYTHON
fi
# @@CONFIGURED_PYTHON@@
case "${OS:-}" in
  Windows_NT) run_now py -3 ;;
  *) run_now python3 ;;
esac

payload=$(cat; printf x)
payload=${payload%x}

attempt() {
  command -v "$1" >/dev/null 2>&1 || return 1
  # shellcheck disable=SC2086
  printf '%s' "$payload" | "$@" "$hook" $arguments
  status=$?
  case $status in
    0|2) exit "$status" ;;
  esac
  return 1
}

attempt python
attempt python3
finish_without_verdict "không tìm thấy Python 3.8+ để chạy hook; đặt FULL_SPECKIT_HOOK_PYTHON hoặc runtime.hookPython."
