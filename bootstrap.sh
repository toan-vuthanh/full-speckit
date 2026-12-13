#!/usr/bin/env bash
# Full Speckit Starter - macOS bootstrap (counterpart of bootstrap.ps1).
# Verifies Git, uv, Python and Spec Kit, installs what is missing, then runs install.sh.
# With --offline everything comes from vendor/offline-macos (built by build-offline-bundle.sh):
# no Homebrew, PyPI or GitHub access. Runs on the stock macOS bash 3.2: call it with 'bash'.
set -euo pipefail

starter_root="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=branding/banner.sh
source "$starter_root/branding/banner.sh"

target_path="."
profile="full-governed"
integration="codex"
specify_version=""
prerequisites_only=0
dry_run=0
offline=0
no_banner=0
install_args=()

usage() {
  cat <<'EOF'
Full Speckit Starter - macOS bootstrap

Usage:
  bash bootstrap.sh [--target PATH] [--profile NAME] [--integration AGENT] [options]

Core options:
  --target PATH              Project folder. Default: current folder.
  --profile NAME             lean-delivery, new-project, brownfield-maintenance,
                             jira-support, full-governed (default).
  --integration AGENT        claude, copilot, codex (default).
  --specify-version VER      Override the pinned Spec Kit version (online only).
  --prerequisites-only       Verify/install prerequisites, then stop.
  --offline                  Use the bundled vendor/offline-macos payload (uv, Python,
                             wheels) and vendor/ extension mirrors; no network access.
  --dry-run                  Print planned actions without changing the system.
  --no-banner                Do not display the banner.

Passed through to install.sh:
  --skip-init  --force  --reinstall-extensions  --switch-integration
  --skip-agents  --skip-workflows

Examples:
  bash bootstrap.sh --offline --target ~/work/customer-app --profile full-governed --integration claude --force
  bash bootstrap.sh --offline --prerequisites-only
  bash bootstrap.sh --offline --target . --integration claude --dry-run

Jira MCP (-ConfigureJira) is only available in bootstrap.ps1 and needs network access.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --target) target_path="$2"; shift 2 ;;
    --profile) profile="$2"; shift 2 ;;
    --integration) integration="$2"; shift 2 ;;
    --specify-version) specify_version="$2"; shift 2 ;;
    --prerequisites-only) prerequisites_only=1; shift ;;
    --offline) offline=1; install_args+=(--offline); shift ;;
    --dry-run) dry_run=1; install_args+=(--dry-run); shift ;;
    --no-banner) no_banner=1; shift ;;
    --skip-init|--force|--reinstall-extensions|--switch-integration|--skip-agents|--skip-workflows)
      install_args+=("$1"); shift ;;
    --configure-jira|--jira-url|--jira-project-key)
      echo "Jira MCP setup is not supported by bootstrap.sh (it needs network access); use bootstrap.ps1 or register the MCP server manually." >&2; exit 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

case "$integration" in claude|copilot|codex) ;; *) echo "Unsupported integration: $integration" >&2; exit 2 ;; esac
[[ -f "$starter_root/profiles/$profile.txt" ]] || { echo "Unknown profile: $profile" >&2; exit 2; }

if [[ "$no_banner" == "0" ]]; then
  show_starter_banner "bash bootstrap.sh" "$(tr -d '\r\n' < "$starter_root/VERSION")"
fi

step() { printf '[Full Speckit bootstrap] %s\n' "$*"; }
warn() { printf 'WARNING: %s\n' "$*" >&2; }
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
plan() { printf '  DRY-RUN: '; printf '%q ' "$@"; printf '\n'; }

[[ "$(uname -s)" == "Darwin" ]] || die "bootstrap.sh supports macOS. On Linux install git, uv, python3 and Spec Kit, then run install.sh."

# Reads a dotted key from prerequisites.lock.json with any Python 3 (offline: the bundled one).
lock_value() { "$1" -c 'import json,sys
d=json.load(open(sys.argv[1],encoding="utf-8-sig"))
for k in sys.argv[2].split("."): d=d[k]
print(d)' "$starter_root/prerequisites.lock.json" "$2"; }

# Native architecture, also when this shell runs under Rosetta.
arch="$(uname -m)"
if [[ "$arch" == "x86_64" && "$(sysctl -n sysctl.proc_translated 2>/dev/null || echo 0)" == "1" ]]; then arch="arm64"; fi
case "$arch" in arm64|x86_64) ;; *) die "Unsupported CPU architecture: $arch" ;; esac

python_usable() { "$1" -c 'import sys; sys.exit(0 if sys.version_info >= (3, 8) else 1)' >/dev/null 2>&1; }
# /usr/bin/python3 and /usr/bin/git are stubs until the Xcode Command Line Tools are installed.
clt_installed() { xcode-select -p >/dev/null 2>&1; }
tool_usable() {
  local path
  path="$(command -v "$1" 2>/dev/null)" || return 1
  if [[ "$path" == "/usr/bin/$1" ]] && ! clt_installed; then return 1; fi
  return 0
}
version_ge() { # version_ge A B: A >= B (x.y.z)
  [[ "$(printf '%s\n%s\n' "$2" "$1" | sort -t. -k1,1n -k2,2n -k3,3n | head -1)" == "$2" ]]
}
unquarantine() { xattr -dr com.apple.quarantine "$1" 2>/dev/null || true; }

local_bin="$HOME/.local/bin"
case ":$PATH:" in *":$local_bin:"*) ;; *) export PATH="$local_bin:$PATH" ;; esac

payload=""
bundled_python=""
prerequisites_ready=1

if [[ "$offline" == "1" ]]; then
  # Verify the payload before running anything from it: the bundled Python reads the lock file
  # below. Only shasum (Perl, part of macOS), find and awk are used until then. The payload
  # folder is fixed (prerequisites.lock.json offlineMacos.payload; checked once Python runs).
  payload="$starter_root/vendor/offline-macos"
  [[ -f "$payload/SHA256SUMS.txt" ]] || die "Offline payload has no SHA256SUMS.txt. Use the zip built by build-offline-bundle.sh."
  grep -q '  python/' "$payload/SHA256SUMS.txt" || die "SHA256SUMS.txt does not cover the bundled Python. Rebuild the offline zip with the current build-offline-bundle.sh (older zips did not checksum python/)."
  unquarantine "$payload"
  # Integrity: every listed file matches; nothing unlisted (uv would use an extra wheel); symlinks
  # (bin/python3 -> python3.12) stay inside their folder. Skip rules match payload_manifest in
  # build-offline-bundle.sh: __pycache__ and *.pdb are not listed.
  problems="$(cd "$payload" && {
    shasum -a 256 -c SHA256SUMS.txt 2>/dev/null | grep -v ': OK$' || true
    find . -name __pycache__ -type d -prune -o -type f ! -name SHA256SUMS.txt ! -name .DS_Store ! -name '*.pdb' -print \
      | sed 's|^\./||' | awk 'NR == FNR { sub(/^[0-9a-fA-F]+  /, ""); listed[$0] = 1; next } !($0 in listed) { print "not in SHA256SUMS.txt: " $0 }' SHA256SUMS.txt -
    find . -type l | while IFS= read -r link; do
      target="$(readlink "$link")"
      if [[ -z "$target" || "$target" == */* ]]; then echo "symlink leaves its folder: ${link#./}"; fi
    done
  })"
  [[ -z "$problems" ]] || die "Offline payload failed integrity verification:
$(printf '%s\n' "$problems" | head -10)
Re-extract the offline zip or rebuild it with build-offline-bundle.sh."
  step "Offline payload verified: $(grep -c . "$payload/SHA256SUMS.txt") files match SHA256SUMS.txt"
  chmod -R u+rwX,go+rX "$payload"

  case "$arch" in arm64) py_arch=aarch64 ;; *) py_arch=x86_64 ;; esac
  payload_python_dir="$(find "$payload/python" -maxdepth 1 -type d -name "cpython-*-macos-$py_arch-none" 2>/dev/null | head -1)"
  [[ -n "$payload_python_dir" ]] || die "Offline payload has no Python for $arch in vendor/offline-macos/python. Use the macOS offline zip built by build-offline-bundle.sh."
  python_usable "$payload_python_dir/bin/python3" || die "The bundled Python ($payload_python_dir) does not run on this Mac (macOS 11+ required)."
  lock_py="$payload_python_dir/bin/python3"
  [[ "$starter_root/$(lock_value "$lock_py" offlineMacos.payload)" == "$payload" ]] || die "prerequisites.lock.json names another offline payload than vendor/offline-macos."
  pinned_version="$(lock_value "$lock_py" specifyCli.version)"
  [[ -z "$specify_version" || "$specify_version" == "$pinned_version" ]] || die "Offline payload only contains Spec Kit CLI $pinned_version."
  specify_version="$pinned_version"
  step "Offline mode: using bundled payload $payload ($arch)"
else
  lock_py=""
  for candidate in python3 /usr/local/bin/python3 /opt/homebrew/bin/python3; do
    if tool_usable "$candidate" && python_usable "$candidate"; then lock_py="$candidate"; break; fi
  done
  [[ -n "$lock_py" ]] || die "Python 3.8+ was not found. Install it (Xcode Command Line Tools, Homebrew or python.org) or rerun with --offline."
  [[ -n "$specify_version" ]] || specify_version="$(lock_value "$lock_py" specifyCli.version)"
fi
min_version="$(lock_value "$lock_py" specifyCli.minimumVersion)"
version_ge "$specify_version" "$min_version" || die "Spec Kit $specify_version is below the bundle minimum $min_version."

# --- Git -----------------------------------------------------------------------------------
if tool_usable git; then
  step "Git detected: $(command -v git)"
else
  msg="Git was not found. On macOS install the Xcode Command Line Tools ('xcode-select --install', or offline the 'Command Line Tools for Xcode' .dmg from developer.apple.com) and rerun."
  if [[ "$prerequisites_only" == "1" || "$dry_run" == "1" ]]; then warn "$msg"; prerequisites_ready=0
  else die "$msg Spec Kit projects must be git repositories."
  fi
fi

# --- uv ------------------------------------------------------------------------------------
uv_cmd="$(command -v uv 2>/dev/null || true)"
if [[ -n "$uv_cmd" ]]; then
  step "uv detected: $uv_cmd"
elif [[ "$offline" == "1" ]]; then
  triple="$(lock_value "$lock_py" "offlineMacos.arches.$arch.uvTriple")"
  [[ -x "$payload/uv/$triple/uv" ]] || die "Offline payload has no uv for $triple."
  if [[ "$dry_run" == "1" ]]; then
    plan cp "$payload/uv/$triple/uv" "$payload/uv/$triple/uvx" "$local_bin/"
    uv_cmd="$payload/uv/$triple/uv"
  else
    step "Installing bundled uv $(lock_value "$lock_py" offlineMacos.uvVersion) into $local_bin"
    mkdir -p "$local_bin"
    cp -f "$payload/uv/$triple/uv" "$payload/uv/$triple/uvx" "$local_bin/"
    chmod 755 "$local_bin/uv" "$local_bin/uvx"
    unquarantine "$local_bin/uv"; unquarantine "$local_bin/uvx"
    uv_cmd="$local_bin/uv"
    "$uv_cmd" --version >/dev/null || die "Bundled uv was copied to $local_bin but is not runnable."
  fi
else
  die "uv was not found. Install it ('brew install uv' or https://docs.astral.sh/uv/) or rerun with --offline."
fi

# --- Bundled Python (offline) ---------------------------------------------------------------
if [[ "$offline" == "1" ]]; then
  # Copied to a stable per-user folder: the specify tool venv keeps pointing at it after the
  # extracted bundle is deleted. No spaces in the path (venv launchers dislike them).
  python_home="$HOME/.local/share/full-speckit/$(basename "$payload_python_dir")"
  bundled_python="$python_home/bin/python3"
  # Fingerprint of this payload's interpreter: a copy made from another payload (or changed
  # since) is replaced.
  python_rel="python/$(basename "$payload_python_dir")/"
  python_stamp="$(grep -F "  $python_rel" "$payload/SHA256SUMS.txt" | LC_ALL=C sort | shasum -a 256 | cut -d' ' -f1)"
  stamp_file="$python_home/.full-speckit-payload.sha256"
  if [[ -x "$bundled_python" && "$(cat "$stamp_file" 2>/dev/null)" == "$python_stamp" ]] && python_usable "$bundled_python"; then
    step "Bundled Python present: $python_home"
  elif [[ "$dry_run" == "1" ]]; then
    plan cp -R "$payload_python_dir" "$python_home"
    # install.sh would run on this interpreter, which a dry run does not copy.
    prerequisites_ready=0
  else
    step "Installing bundled Python into $python_home"
    rm -rf -- "$python_home"
    mkdir -p "$(dirname "$python_home")"
    cp -R "$payload_python_dir" "$python_home"
    unquarantine "$python_home"
    python_usable "$bundled_python" || die "Bundled Python at $python_home is not runnable."
    printf '%s\n' "$python_stamp" > "$stamp_file"
  fi
fi

# --- Spec Kit CLI ----------------------------------------------------------------------------
installed_version=""
if command -v specify >/dev/null 2>&1; then
  installed_version="$(specify --version 2>/dev/null | grep -Eo '[0-9]+\.[0-9]+\.[0-9]+' | head -1 || true)"
fi
need_specify=0
if [[ -z "$installed_version" ]] || ! version_ge "$installed_version" "$min_version"; then need_specify=1; fi
if [[ "$need_specify" == "1" ]]; then
  package="$(lock_value "$lock_py" specifyCli.package)"
  args=(tool install --force "$package==$specify_version")
  # Same dependency set as the offline payload (requirements/offline-<platform>.txt, with hashes),
  # online too, unless another CLI version was requested.
  constraints="$starter_root/requirements/offline-$(lock_value "$lock_py" "offlineMacos.arches.$arch.wheelPlatform").txt"
  if [[ -f "$constraints" && "$specify_version" == "$(lock_value "$lock_py" specifyCli.version)" ]]; then
    args+=(--constraints "$constraints")
  fi
  if [[ "$offline" == "1" ]]; then
    args+=(--offline --no-index --find-links "$payload/wheels" --python "$bundled_python")
  fi
  if [[ "$dry_run" == "1" ]]; then
    plan "$uv_cmd" "${args[@]}"
    prerequisites_ready=0
  else
    step "Installing Spec Kit CLI $specify_version${installed_version:+ (found $installed_version)}"
    UV_PYTHON_DOWNLOADS=$([[ "$offline" == "1" ]] && echo never || echo automatic) "$uv_cmd" "${args[@]}"
    tool_bin="$("$uv_cmd" tool dir --bin 2>/dev/null || echo "$local_bin")"
    case ":$PATH:" in *":$tool_bin:"*) ;; *) export PATH="$tool_bin:$PATH" ;; esac
    hash -r
    command -v specify >/dev/null || die "Spec Kit installation completed, but 'specify' is not on PATH."
    installed_version="$(specify --version | grep -Eo '[0-9]+\.[0-9]+\.[0-9]+' | head -1)"
    version_ge "$installed_version" "$min_version" || die "Spec Kit CLI $min_version+ is required; found $installed_version."
  fi
else
  step "Spec Kit CLI $installed_version detected"
fi

# --- python3 for hooks and Spec Kit scripts -------------------------------------------------
# Claude Code hooks (run-hook.sh) and Spec Kit's scripts call 'python3' at run time. Without the
# Command Line Tools that is a stub, so expose the bundled interpreter (with PyYAML) instead.
installer_python="$lock_py"
rc_exports=('export PATH="$HOME/.local/bin:$PATH"')
if [[ "$offline" == "1" ]]; then
  installer_python="$bundled_python"
  if [[ "$dry_run" == "1" ]]; then
    plan "$uv_cmd" pip install --offline --no-index --find-links "$payload/wheels" --python "$bundled_python" --break-system-packages pyyaml
  elif ! "$bundled_python" -c 'import yaml' >/dev/null 2>&1; then
    step "Adding PyYAML to the bundled Python"
    "$uv_cmd" pip install --quiet --offline --no-index --find-links "$payload/wheels" \
      --python "$bundled_python" --break-system-packages pyyaml
  fi
  if tool_usable python3 && python_usable python3; then
    step "python3 detected: $(command -v python3)"
    if ! python3 -c 'import yaml' >/dev/null 2>&1; then
      # Spec Kit's scripts prefer SPECKIT_PYTHON_EXECUTABLE over python3.
      step "$(command -v python3) has no PyYAML: Spec Kit scripts will use the bundled Python (SPECKIT_PYTHON_EXECUTABLE)"
      export SPECKIT_PYTHON_EXECUTABLE="$bundled_python"
      rc_exports+=("export SPECKIT_PYTHON_EXECUTABLE=\"$bundled_python\"")
    fi
  elif [[ "$dry_run" == "1" ]]; then
    plan ln -sf "$bundled_python" "$local_bin/python3"
  else
    step "No usable python3: linking the bundled Python as $local_bin/python3"
    ln -sf "$bundled_python" "$local_bin/python3"
    hash -r
  fi
fi

# --- Agent CLI -----------------------------------------------------------------------------
case "$integration" in
  claude) command -v claude >/dev/null || warn "Claude Code CLI was not found. Project setup continues; install it before use." ;;
  codex) command -v codex >/dev/null || warn "Codex CLI was not found. Project setup continues; install it before use." ;;
  copilot) step "GitHub Copilot selected; use VS Code with the GitHub Copilot extension or Copilot CLI." ;;
esac

# --- PATH persistence ------------------------------------------------------------------------
if [[ "$dry_run" == "0" ]]; then
  rc="$HOME/.zshrc"; [[ "${SHELL:-}" == */bash ]] && rc="$HOME/.bash_profile"
  for line in "${rc_exports[@]}"; do
    grep -qsF "$line" "$rc" && continue
    grep -qsF '# Added by Full Speckit bootstrap' "$rc" || printf '\n# Added by Full Speckit bootstrap\n' >> "$rc"
    printf '%s\n' "$line" >> "$rc"
    step "Added to $rc: $line (open a new terminal to pick it up)"
  done
fi

if [[ "$prerequisites_only" == "1" ]]; then
  if [[ "$prerequisites_ready" == "1" ]]; then echo "Prerequisites are ready."
  else echo "Prerequisite check completed; see the warnings/planned actions above."; fi
  exit 0
fi

if [[ "$dry_run" == "1" && "$prerequisites_ready" == "0" ]]; then
  plan bash "$starter_root/install.sh" --target "$target_path" --profile "$profile" --integration "$integration" ${install_args[@]+"${install_args[@]}"}
  echo "Bootstrap dry-run completed; install.sh was not run because prerequisite installation was only simulated."
  exit 0
fi

step "Running the customer starter installer"
FULL_SPECKIT_PYTHON="$installer_python" exec bash "$starter_root/install.sh" \
  --target "$target_path" --profile "$profile" --integration "$integration" --no-banner ${install_args[@]+"${install_args[@]}"}
