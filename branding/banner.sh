#!/usr/bin/env bash

show_starter_banner() {
  local entry_point="${1:-./install.sh}"
  local version="${2:-}"
  local reset='' blue='' cyan='' yellow='' white='' gray=''
  if [[ -t 1 && -z "${NO_COLOR:-}" ]]; then
    reset=$'\033[0m'; blue=$'\033[94m'; cyan=$'\033[96m'
    yellow=$'\033[93m'; white=$'\033[97m'; gray=$'\033[90m'
  fi

  printf '\n%s%s%s\n' "$blue"   '███████╗██╗   ██╗██╗     ██╗     ' "$reset"
  printf '%s%s%s\n'   "$blue"   '██╔════╝██║   ██║██║     ██║     ' "$reset"
  printf '%s%s%s\n'   "$cyan"   '█████╗  ██║   ██║██║     ██║     ' "$reset"
  printf '%s%s%s\n'   "$cyan"   '██╔══╝  ██║   ██║██║     ██║     ' "$reset"
  printf '%s%s%s\n'   "$yellow" '██║     ╚██████╔╝███████╗███████╗' "$reset"
  printf '%s%s%s\n\n' "$white"  '╚═╝      ╚═════╝ ╚══════╝╚══════╝' "$reset"
  printf '%s%s%s\n'   "$blue"   '███████╗██████╗ ███████╗ ██████╗██╗  ██╗██╗████████╗' "$reset"
  printf '%s%s%s\n'   "$blue"   '██╔════╝██╔══██╗██╔════╝██╔════╝██║ ██╔╝██║╚══██╔══╝' "$reset"
  printf '%s%s%s\n'   "$cyan"   '███████╗██████╔╝█████╗  ██║     █████╔╝ ██║   ██║   ' "$reset"
  printf '%s%s%s\n'   "$cyan"   '╚════██║██╔═══╝ ██╔══╝  ██║     ██╔═██╗ ██║   ██║   ' "$reset"
  printf '%s%s%s\n'   "$yellow" '███████║██║     ███████╗╚██████╗██║  ██╗██║   ██║   ' "$reset"
  printf '%s%s%s\n'   "$white"  '╚══════╝╚═╝     ╚══════╝ ╚═════╝╚═╝  ╚═╝╚═╝   ╚═╝   ' "$reset"
  printf '\n%s          Full Speckit - Spec-Driven Delivery Toolkit%s%s\n' "$yellow" "${version:+ v$version}" "$reset"
  printf '%s              Run '\''%s --help'\'' for usage information%s\n\n' "$gray" "$entry_point" "$reset"
}

