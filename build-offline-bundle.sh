#!/usr/bin/env bash
# Maintainer script, run on a Mac (or Linux) WITH internet access. It fills the offline payload
# (uv, standalone CPython, specify-cli wheelhouse), optionally refreshes vendor/mirror/extensions,
# then zips the starter so it installs air-gapped.
#   --platform macos (default): vendor/offline-macos for Apple Silicon and Intel -> bash bootstrap.sh --offline
#   --platform windows: vendor/offline for win_amd64 (same payload as build-offline-bundle.ps1) -> .\bootstrap.ps1 -Offline
#
# Usage: bash build-offline-bundle.sh [--platform macos|windows] [--arch arm64|x86_64|all] [--output ZIP]
#          [--refresh-mirrors] [--skip-zip] [--package-only] [--include-windows] [--skip-verify]
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
platform="macos"
arch="all"
output_path=""
refresh_mirrors=0
skip_zip=0
package_only=0
include_windows=0
skip_verify=0

usage() { sed -n '2,10p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --platform) platform="$2"; shift 2 ;;
    --arch) arch="$2"; shift 2 ;;
    --output) output_path="$2"; shift 2 ;;
    --refresh-mirrors) refresh_mirrors=1; shift ;;
    --skip-zip) skip_zip=1; shift ;;
    --package-only) package_only=1; shift ;;
    --include-windows) include_windows=1; shift ;;
    --skip-verify) skip_verify=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage; exit 2 ;;
  esac
done
case "$arch" in
  all) arches=(arm64 x86_64) ;;
  arm64|x86_64) arches=("$arch") ;;
  *) echo "--arch must be arm64, x86_64 or all" >&2; exit 2 ;;
esac
case "$platform" in macos|windows) ;; *) echo "--platform must be macos or windows" >&2; exit 2 ;; esac

step() { printf '[Full Speckit offline-%s] %s\n' "$platform" "$*"; }
die() { echo "ERROR: $*" >&2; exit 1; }

for tool in curl tar shasum zip python3 git; do
  command -v "$tool" >/dev/null || die "$tool is required"
done

lock() { python3 -c 'import json,sys; d=json.load(open(sys.argv[1],encoding="utf-8-sig"))
for k in sys.argv[2].split("."): d=d[k]
print(d)' "$root/prerequisites.lock.json" "$1"; }

if [[ "$platform" == "windows" ]]; then lock_block="offline"; else lock_block="offlineMacos"; fi
uv_version="$(lock "$lock_block.uvVersion")"
python_version="$(lock "$lock_block.pythonVersion")"
payload_rel="$(lock "$lock_block.payload")"
spec_package="$(lock specifyCli.package)"
spec_version="$(lock specifyCli.version)"
bundle_version="$(tr -d '\r\n' < "$root/VERSION")"

payload="$root/$payload_rel"
uv_dir="$payload/uv"
python_dir="$payload/python"
wheel_dir="$payload/wheels"
sums="$payload/SHA256SUMS.txt"

payload_manifest() {
  # SHA256SUMS.txt lines for the payload; python/ is excluded (it rebuilds __pycache__).
  (cd "$payload" && find . -type f ! -path './python/*' ! -name SHA256SUMS.txt ! -name '.DS_Store' -print \
    | sed 's|^\./||' | LC_ALL=C sort | while IFS= read -r file; do
        printf '%s  %s\n' "$(shasum -a 256 "$file" | cut -d' ' -f1)" "$file"
      done)
}

check_extension_sources() {
  python3 - "$root" <<'PY'
import json, os, sys
root = sys.argv[1]
lock = json.load(open(os.path.join(root, "extensions.lock.json"), encoding="utf-8"))
missing = []
for ext in lock["extensions"]:
    if ext.get("bundled") or ext.get("onlineOnly"):
        continue
    folder = ext.get("source") or ext.get("mirror")
    if not folder or not os.path.isfile(os.path.join(root, folder, "extension.yml")):
        missing.append(ext["id"])
if missing:
    sys.exit("No offline source for: " + ", ".join(missing) + " (rerun with --refresh-mirrors)")
PY
}

host_arch() { case "$(uname -m)" in arm64|aarch64) echo arm64 ;; *) echo x86_64 ;; esac; }

verify_windows_wheels() {
  # Cannot run Windows binaries here: prove the wheelhouse alone resolves specify-cli for win_amd64.
  local build_uv tmp
  build_uv="$(command -v uv || true)"
  [[ -n "$build_uv" ]] || { step "uv not on PATH: skipping the Windows resolution check"; return 0; }
  tmp="$(mktemp -d "${TMPDIR:-/tmp}/full-speckit-verify-XXXXXX")"
  step "Verifying $spec_package==$spec_version resolves offline for Windows from the wheelhouse"
  if ! echo "$spec_package==$spec_version" | UV_CACHE_DIR="$tmp/cache" "$build_uv" pip compile - --quiet --offline --no-index \
      --find-links "$wheel_dir" --python-platform x86_64-pc-windows-msvc --python-version "$python_version" \
      --only-binary :all: -o "$tmp/resolved.txt" >"$tmp/log" 2>&1; then
    cat "$tmp/log" >&2; rm -rf "$tmp"; die "Windows wheelhouse does not resolve $spec_package==$spec_version"
  fi
  rm -rf "$tmp"
  step "Windows resolution check passed"
}

verify_offline_install() {
  [[ "$platform" == "windows" ]] && { verify_windows_wheels; return; }
  # Installs specify-cli from the wheelhouse with the bundled Python of the build host's
  # architecture, fully offline, into a throwaway tool dir.
  local host py uv_bin tmp
  host="$(host_arch)"
  [[ "$(uname -s)" == "Darwin" ]] || { step "Not on macOS: skipping offline install check"; return 0; }
  py="$(find "$python_dir" -path "*-macos-$( [[ $host == arm64 ]] && echo aarch64 || echo x86_64 )-none/bin/python3" | head -1)"
  uv_bin="$uv_dir/$(lock "offlineMacos.arches.$host.uvTriple")/uv"
  if [[ -z "$py" || ! -x "$uv_bin" ]]; then step "No $host payload: skipping offline install check"; return 0; fi
  tmp="$(mktemp -d "${TMPDIR:-/tmp}/full-speckit-verify-XXXXXX")"
  step "Verifying an offline install of $spec_package==$spec_version ($host)"
  if ! UV_TOOL_DIR="$tmp/tools" UV_TOOL_BIN_DIR="$tmp/bin" UV_CACHE_DIR="$tmp/cache" UV_PYTHON_DOWNLOADS=never \
      "$uv_bin" tool install --offline --no-index --find-links "$wheel_dir" --python "$py" "$spec_package==$spec_version" >"$tmp/log" 2>&1; then
    cat "$tmp/log" >&2; rm -rf "$tmp"; die "Offline install check failed"
  fi
  "$tmp/bin/specify" --version | grep -q "$spec_version" || { rm -rf "$tmp"; die "Installed specify does not report $spec_version"; }
  rm -rf "$tmp"
  step "Offline install check passed"
}

new_offline_zip() {
  check_extension_sources
  if command -v pwsh >/dev/null; then
    pwsh -NoProfile -File "$root/checks/validate-bundle.ps1" -StarterPath "$root" || die "Bundle validation failed; fix it before packaging."
  else
    step "pwsh not found: skipped checks/validate-bundle.ps1 (extension sources checked)"
  fi
  local zip_path="$output_path" staging name
  if [[ -z "$zip_path" && "$platform" == "windows" ]]; then
    zip_path="$root/dist/full-speckit-offline-$bundle_version-$(lock offline.wheelPlatform).zip"
  fi
  [[ -n "$zip_path" ]] || zip_path="$root/dist/full-speckit-offline-$bundle_version-macos-$arch.zip"
  mkdir -p "$(dirname "$zip_path")"
  zip_path="$(cd "$(dirname "$zip_path")" && pwd)/$(basename "$zip_path")"
  rm -f -- "$zip_path" "$zip_path.sha256"
  staging="$(mktemp -d "${TMPDIR:-/tmp}/full-speckit-offline-XXXXXX")"
  for entry in "$root"/* "$root"/.[!.]*; do
    [[ -e "$entry" ]] || continue
    name="$(basename "$entry")"
    case "$name" in .git|dist|.upgrade-backup|.install-cache|.pytest_cache|.DS_Store) continue ;; esac
    cp -R "$entry" "$staging/"
  done
  # Each zip carries its own platform's payload (macOS may add the Windows one on request).
  if [[ "$platform" == "windows" ]]; then rm -rf -- "$staging/vendor/offline-macos"
  elif [[ "$include_windows" != "1" ]]; then rm -rf -- "$staging/vendor/offline"
  fi
  find "$staging" \( -name __pycache__ -o -name .pytest_cache \) -type d -prune -exec rm -rf {} +
  find "$staging" -name .DS_Store -type f -delete
  # Bash scripts with CRLF fail on macOS/Linux (happens when files are copied outside Git).
  # The downloaded payload (vendor/offline*) is upstream's and is skipped.
  local crlf
  crlf="$(cd "$staging" && find . -path './vendor/offline*' -prune -o -name '*.sh' -type f -exec grep -l $'\r' {} + || true)"
  if [[ -n "$crlf" ]]; then
    rm -rf -- "$staging"
    die "CRLF line endings in shell scripts (re-checkout them from Git):"$'\n'"$crlf"
  fi
  # Windows CPython debug symbols: not needed at runtime (python/ is not checksummed).
  find "$staging/vendor" -name '*.pdb' -type f -delete 2>/dev/null || true
  # -y keeps the interpreter's relative symlinks; -X drops macOS extended attributes.
  (cd "$staging" && zip -qryX "$zip_path" .)
  rm -rf -- "$staging"
  local hash
  hash="$(shasum -a 256 "$zip_path" | cut -d' ' -f1)"
  printf '%s  %s\n' "$hash" "$(basename "$zip_path")" > "$zip_path.sha256"
  step "Offline bundle: $zip_path ($(du -h "$zip_path" | cut -f1 | tr -d ' '))"
  step "SHA-256: $hash (also in $(basename "$zip_path").sha256)"
}

if [[ "$package_only" == "1" ]]; then
  # No network: package the payload already built after checking it is intact.
  [[ -f "$sums" && -d "$uv_dir" && -d "$python_dir" && -d "$wheel_dir" ]] || die "Offline payload is incomplete; run without --package-only to build it."
  if ! diff <(LC_ALL=C sort -k2 "$sums") <(payload_manifest | LC_ALL=C sort -k2) >/dev/null; then
    diff <(LC_ALL=C sort -k2 "$sums") <(payload_manifest | LC_ALL=C sort -k2) >&2 || true
    die "$payload_rel differs from SHA256SUMS.txt; rebuild without --package-only."
  fi
  step "Offline payload matches SHA256SUMS.txt"
  [[ "$skip_verify" == "1" ]] || verify_offline_install
  new_offline_zip
  exit 0
fi

rm -rf -- "$uv_dir" "$python_dir" "$wheel_dir" "$sums"
mkdir -p "$uv_dir" "$python_dir" "$wheel_dir"
work="$(mktemp -d "${TMPDIR:-/tmp}/full-speckit-build-XXXXXX")"
trap 'rm -rf -- "$work"' EXIT

download_checked() { # download_checked URL FILE: fetches URL and its published .sha256
  curl -fsSL --retry 3 -o "$2" "$1"
  curl -fsSL --retry 3 -o "$2.sha256" "$1.sha256"
  [[ "$(cut -d' ' -f1 < "$2.sha256")" == "$(shasum -a 256 "$2" | cut -d' ' -f1)" ]] || die "Checksum mismatch for $1"
}

download_wheels() { # download_wheels UV_PLATFORM WHEEL_PLATFORM
  # pip download --platform evaluates dependency markers (sys_platform, ...) for THIS machine and
  # would skip e.g. pywin32/colorama for Windows. Resolve for the target with uv, then fetch
  # exactly that list.
  local resolved="$work/requirements-$2.txt"
  step "Downloading wheels for $spec_package==$spec_version ($2, py$python_version)"
  echo "$spec_package==$spec_version" | "$build_uv" pip compile - --quiet --no-header --no-annotate \
    --python-platform "$1" --python-version "$python_version" --only-binary :all: -o "$resolved"
  "$build_uv" run --no-project --python "$python_version" --with pip -- \
    python -m pip download --no-deps -r "$resolved" --dest "$wheel_dir" --quiet \
    --only-binary=:all: --platform "$2" --python-version "$python_version" --implementation cp
}

if [[ "$platform" == "windows" ]]; then
  command -v unzip >/dev/null || die "unzip is required"
  build_uv="$(command -v uv || true)"
  [[ -n "$build_uv" ]] || die "uv is required on this machine to build the Windows payload"
  # 1. uv for Windows (pinned).
  asset="$(lock offline.uvAsset)"
  step "Downloading uv $uv_version ($asset)"
  download_checked "https://github.com/astral-sh/uv/releases/download/$uv_version/$asset" "$work/$asset"
  unzip -q -o "$work/$asset" -d "$uv_dir"
  [[ -f "$uv_dir/uv.exe" ]] || die "uv.exe not found in $asset"
  # 2. Standalone CPython for Windows. uv cannot install a Windows interpreter on macOS/Linux,
  #    so take the python-build-standalone archive uv itself would use.
  request="cpython-$python_version-windows-x86_64-none"
  listing="$("$build_uv" python list "$request" --all-platforms --show-urls | awk 'NF >= 2 && $2 ~ /^https:/ { print; exit }')"
  [[ -n "$listing" ]] || die "uv knows no download for $request"
  python_name="$(awk '{ print $1 }' <<< "$listing")"
  python_url="$(awk '{ print $2 }' <<< "$listing" | sed 's/-install_only_stripped\.tar\.gz$/-install_only.tar.gz/')"
  step "Downloading $python_name"
  curl -fsSL --retry 3 -o "$work/python.tar.gz" "$python_url"
  mkdir -p "$work/py"
  tar -xzf "$work/python.tar.gz" -C "$work/py"
  [[ -f "$work/py/python/python.exe" ]] || die "python.exe not found in $python_url"
  mv "$work/py/python" "$python_dir/$python_name"
  # 3. Wheelhouse for specify-cli and all dependencies, pinned to the Windows platform.
  download_wheels x86_64-pc-windows-msvc "$(lock offline.wheelPlatform)"
fi

# 1. uv standalone binaries (pinned), one per architecture.
[[ "$platform" == "windows" ]] && arches=()
for a in ${arches[@]+"${arches[@]}"}; do
  asset="$(lock "offlineMacos.arches.$a.uvAsset")"
  triple="$(lock "offlineMacos.arches.$a.uvTriple")"
  step "Downloading uv $uv_version ($triple)"
  curl -fsSL --retry 3 -o "$work/$asset" "https://github.com/astral-sh/uv/releases/download/$uv_version/$asset"
  curl -fsSL --retry 3 -o "$work/$asset.sha256" "https://github.com/astral-sh/uv/releases/download/$uv_version/$asset.sha256"
  expected="$(cut -d' ' -f1 < "$work/$asset.sha256")"
  actual="$(shasum -a 256 "$work/$asset" | cut -d' ' -f1)"
  [[ "$expected" == "$actual" ]] || die "Checksum mismatch for $asset"
  mkdir -p "$uv_dir/$triple"
  tar -xzf "$work/$asset" -C "$work"
  cp "$work/uv-$triple/uv" "$work/uv-$triple/uvx" "$uv_dir/$triple/"
  chmod 755 "$uv_dir/$triple/uv" "$uv_dir/$triple/uvx"
done

# uv used for the build itself: one on PATH, else the downloaded one for this Mac.
[[ "$platform" == "windows" ]] || build_uv="$(command -v uv || true)"
if [[ -z "$build_uv" ]]; then
  build_uv="$uv_dir/$(lock "offlineMacos.arches.$(host_arch).uvTriple")/uv"
  [[ -x "$build_uv" ]] || die "No uv to run the build; install uv or include --arch $(host_arch)"
fi

# 2. Standalone CPython per architecture (so the target never downloads an interpreter).
for a in ${arches[@]+"${arches[@]}"}; do
  request="$(lock "offlineMacos.arches.$a.pythonRequest")"
  step "Installing standalone $request into $payload_rel/python"
  UV_PYTHON_INSTALL_DIR="$work/python" "$build_uv" python install "$request" --install-dir "$work/python" --no-bin
done
# Keep only the versioned folders: uv also leaves absolute symlinks and lock files behind.
[[ "$platform" == "windows" ]] || for dir in "$work/python"/cpython-*; do
  [[ -d "$dir" && ! -L "$dir" ]] && cp -R "$dir" "$python_dir/"
done
ls "$python_dir"/cpython-* >/dev/null 2>&1 || die "No Python was installed into $python_dir"

# 3. Wheelhouse for specify-cli and all dependencies, per architecture, into one folder.
for a in ${arches[@]+"${arches[@]}"}; do
  download_wheels "$(lock "offlineMacos.arches.$a.uvTriple")" "$(lock "offlineMacos.arches.$a.wheelPlatform")"
done
ls "$wheel_dir"/specify_cli-"$spec_version"-*.whl >/dev/null 2>&1 || die "specify-cli $spec_version wheel was not downloaded."

# 4. Optional: re-snapshot pristine extension mirrors from their pinned tags.
python3 - "$root" "$refresh_mirrors" <<'PY' | while IFS=$'\t' read -r id ref repository dest; do
import json, os, sys
root, refresh = sys.argv[1], sys.argv[2] == "1"
for ext in json.load(open(os.path.join(root, "extensions.lock.json"), encoding="utf-8"))["extensions"]:
    mirror = ext.get("mirror")
    if mirror and (refresh or not os.path.isfile(os.path.join(root, mirror, "extension.yml"))):
        print("\t".join([ext["id"], ext["ref"], ext["repository"], os.path.join(root, mirror)]))
PY
  step "Mirroring $id $ref"
  rm -rf -- "$dest"
  git -c advice.detachedHead=false clone -q --depth 1 --branch "$ref" "$repository" "$dest"
  rm -rf -- "$dest/.git"
done
check_extension_sources

# 5. Integrity manifest of the offline payload.
payload_manifest > "$sums"
step "Wrote $payload_rel/SHA256SUMS.txt ($(wc -l < "$sums" | tr -d ' ') files)"

[[ "$skip_verify" == "1" ]] || verify_offline_install

if [[ "$skip_zip" == "1" ]]; then step "Offline payload ready in $payload_rel (zip skipped)"; exit 0; fi

# 6. Validate and zip the starter.
new_offline_zip
