[CmdletBinding()]
param(
    [string]$OutputPath,
    [switch]$RefreshMirrors,
    [switch]$SkipZip,
    [switch]$PackageOnly,
    [switch]$AllowDirty,
    [switch]$RefreshRequirements,
    [Alias("h")]
    [switch]$Help
)

# Maintainer script, run on a machine WITH internet access. It fills vendor/offline/
# (uv binary, standalone Python, specify-cli wheelhouse) and optionally refreshes
# vendor/mirror/extensions, then zips the whole starter so it installs air-gapped:
#   .\bootstrap.ps1 -Offline ...   (or .\install.ps1 -Offline ... when specify is already installed)
# The zip holds only Git-tracked files (plus new vendor/mirror files and the payload), so local
# secrets or settings never ship. Commit first, or pass -AllowDirty for a test build.
# Wheels come from requirements/offline-win_amd64.txt (committed, with hashes);
# -RefreshRequirements re-resolves it from PyPI after a CLI bump (review the diff).

$ErrorActionPreference = "Stop"
$root = $PSScriptRoot
# Get-TreeSha256 / Assert-LockContent (extension content hashes in extensions.lock.json).
. (Join-Path $root "lib/manifest.ps1")

if ($Help) {
    Get-Content $PSCommandPath -TotalCount 21 | Select-Object -Skip 11
    return
}

function Write-Step([string]$Message) { Write-Host ("[Full Speckit offline] {0}" -f $Message) -ForegroundColor Cyan }
function Invoke-Checked([string]$Command, [string[]]$Arguments) {
    # PS 5.1 turns native stderr (progress output) into errors under Stop; relax it locally.
    $previous = $ErrorActionPreference; $ErrorActionPreference = "Continue"
    try { & $Command @Arguments 2>&1 | ForEach-Object { Write-Host $_ } }
    finally { $ErrorActionPreference = $previous }
    if ($LASTEXITCODE -ne 0) { throw "Command failed: $Command $($Arguments -join ' ')" }
}
function Remove-Tree([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) { return }
    Get-ChildItem -LiteralPath $Path -Recurse -Force -ErrorAction SilentlyContinue |
        ForEach-Object { if (-not $_.PSIsContainer) { $_.IsReadOnly = $false } }
    Remove-Item -LiteralPath $Path -Recurse -Force
}

$prereq = Get-Content (Join-Path $root "prerequisites.lock.json") -Raw -Encoding UTF8 | ConvertFrom-Json
$offline = $prereq.offline
if (-not $offline) { throw "prerequisites.lock.json has no 'offline' block." }
$specSpec = "{0}=={1}" -f $prereq.specifyCli.package, $prereq.specifyCli.version

$offlineRoot = Join-Path $root "vendor/offline"
$uvDir = Join-Path $offlineRoot "uv"
$pythonDir = Join-Path $offlineRoot "python"
$wheelDir = Join-Path $offlineRoot "wheels"

function Get-PayloadManifest {
    # SHA256SUMS.txt lines for vendor/offline. Every file is listed, the bundled CPython included.
    # Skipped: interpreter caches (__pycache__, rebuilt at run time) and debug symbols (*.pdb,
    # removed from the zip). Must match Test-PayloadFileSkipped in bootstrap.ps1.
    Get-ChildItem -LiteralPath $offlineRoot -Recurse -File -Force |
        ForEach-Object {
            $relative = $_.FullName.Substring($offlineRoot.Length + 1).Replace('\', '/')
            $segments = $relative.Split('/')
            if ($relative -eq "SHA256SUMS.txt" -or $_.Name -eq ".DS_Store" -or $_.Name -like "*.pdb" -or $segments -contains "__pycache__") { return }
            [pscustomobject]@{ Relative = $relative; FullName = $_.FullName }
        } |
        Sort-Object Relative |
        ForEach-Object { "{0}  {1}" -f (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.ToLower(), $_.Relative }
}

function Get-GitOutput([string[]]$Arguments) {
    $previous = $ErrorActionPreference; $ErrorActionPreference = "Continue"
    try { $output = & git -C $root @Arguments 2>$null }
    finally { $ErrorActionPreference = $previous }
    if ($LASTEXITCODE -ne 0) { throw "git $($Arguments -join ' ') failed in $root (the zip is staged from a Git checkout)." }
    return @($output)
}

function Get-ShippedFiles {
    # Everything Git tracks, plus mirror/vendored extension files that -RefreshMirrors (or
    # upgrade-bundle.ps1 -Apply) created but are not committed yet. Ignored and other untracked
    # files (.env, secrets/, .claude/settings.local.json, ...) never ship.
    $tracked = Get-GitOutput @("-c", "core.quotepath=off", "ls-files", "--cached")
    $newVendor = Get-GitOutput @("-c", "core.quotepath=off", "ls-files", "--others", "--exclude-standard", "--", "vendor/mirror", "vendor/extensions")
    return @($tracked + $newVendor | Where-Object { $_ } | Sort-Object -Unique)
}

function Assert-CleanTree {
    # Release zips are built from committed sources; mirror changes are expected after -RefreshMirrors.
    $dirty = @(Get-GitOutput @("status", "--porcelain", "--untracked-files=no", "--", ".", ":(exclude)vendor/mirror", ":(exclude)vendor/extensions") | Where-Object { $_ })
    if ($dirty.Count -eq 0) { return }
    if ($AllowDirty) { Write-Warning "-AllowDirty: packaging uncommitted changes:`n  $($dirty -join "`n  ")"; return }
    throw "Uncommitted changes to tracked files (commit them, or pass -AllowDirty for a test build):`n  $($dirty -join "`n  ")"
}

function New-OfflineZip {
    # Validates the starter, then zips it (without git metadata, maintainer state or caches).
    & (Join-Path $root "checks/validate-bundle.ps1") -StarterPath $root
    if ($LASTEXITCODE -ne 0) { throw "Bundle validation failed; fix it before packaging." }
    Assert-CleanTree
    $version = (Get-Content (Join-Path $root "VERSION") -Raw).Trim()
    $zipPath = $OutputPath
    if (-not $zipPath) { $zipPath = Join-Path $root ("dist/full-speckit-offline-{0}-{1}.zip" -f $version, $offline.wheelPlatform) }
    $zipPath = [IO.Path]::GetFullPath($zipPath)
    New-Item -ItemType Directory -Path (Split-Path $zipPath -Parent) -Force | Out-Null
    if (Test-Path -LiteralPath $zipPath) { Remove-Item -LiteralPath $zipPath -Force }
    $staging = Join-Path ([IO.Path]::GetTempPath()) ("full-speckit-offline-{0}" -f [guid]::NewGuid().ToString("N"))
    try {
        New-Item -ItemType Directory -Path $staging | Out-Null
        foreach ($relative in Get-ShippedFiles) {
            $source = Join-Path $root $relative
            if (-not (Test-Path -LiteralPath $source -PathType Leaf)) { continue }  # deleted in the working tree
            $destination = Join-Path $staging $relative
            New-Item -ItemType Directory -Path (Split-Path $destination -Parent) -Force | Out-Null
            Copy-Item -LiteralPath $source -Destination $destination -Force
        }
        # The payload is gitignored, so it is added explicitly. The macOS payload
        # (build-offline-bundle.sh) ships in its own zip.
        New-Item -ItemType Directory -Path (Join-Path $staging "vendor") -Force | Out-Null
        Copy-Item -LiteralPath $offlineRoot -Destination (Join-Path $staging "vendor") -Recurse -Force
        Get-ChildItem -LiteralPath $staging -Recurse -File -Force -Filter ".DS_Store" | ForEach-Object { Remove-Item -LiteralPath $_.FullName -Force }
        # Bash scripts with CRLF fail on macOS/Linux (happens when files are copied outside Git).
        $crlf = @(Get-ChildItem -LiteralPath $staging -Recurse -File -Filter "*.sh" |
                Where-Object { -not $_.FullName.Substring($staging.Length + 1).Replace('\', '/').StartsWith("vendor/offline") } |
                Where-Object { [IO.File]::ReadAllText($_.FullName).Contains("`r") } |
                ForEach-Object { $_.FullName.Substring($staging.Length + 1) })
        if ($crlf.Count -gt 0) { throw "CRLF line endings in shell scripts (re-checkout them from Git):`n  $($crlf -join "`n  ")" }
        # Python caches anywhere, including the bundled interpreter (it rebuilds them; not in SHA256SUMS.txt).
        Get-ChildItem -LiteralPath $staging -Recurse -Directory -Force |
            Where-Object { $_.Name -in @("__pycache__", ".pytest_cache") } |
            Sort-Object { $_.FullName.Length } -Descending | ForEach-Object { Remove-Tree $_.FullName }
        # CPython debug symbols (*.pdb) are not needed at runtime; not in SHA256SUMS.txt.
        Get-ChildItem -LiteralPath (Join-Path $staging "vendor") -Recurse -File -Filter "*.pdb" -Force |
            ForEach-Object { Remove-Item -LiteralPath $_.FullName -Force }
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        [IO.Compression.ZipFile]::CreateFromDirectory($staging, $zipPath, [IO.Compression.CompressionLevel]::Optimal, $false)
    }
    finally { Remove-Tree $staging }
    $hash = (Get-FileHash -LiteralPath $zipPath -Algorithm SHA256).Hash.ToLower()
    # LF, not Set-Content's CRLF: macOS shasum -c and older sha256sum reject a trailing CR.
    [IO.File]::WriteAllText("$zipPath.sha256", ("{0}  {1}`n" -f $hash, (Split-Path $zipPath -Leaf)))
    Write-Step ("Offline bundle: {0} ({1:N1} MB)" -f $zipPath, ((Get-Item $zipPath).Length / 1MB))
    Write-Step "SHA-256: $hash (also in $(Split-Path $zipPath -Leaf).sha256)"
}

if ($PackageOnly) {
    # No network: package the payload already in vendor/offline after checking it is intact.
    $sumsPath = Join-Path $offlineRoot "SHA256SUMS.txt"
    foreach ($required in @($sumsPath, (Join-Path $uvDir "uv.exe"), $pythonDir, $wheelDir)) {
        if (-not (Test-Path -LiteralPath $required)) { throw "Offline payload is incomplete ($required). Run without -PackageOnly to build it." }
    }
    $expected = @(Get-Content -LiteralPath $sumsPath | Where-Object { $_.Trim() } | Sort-Object { ($_ -split '  ', 2)[1] })
    $actual = @(Get-PayloadManifest | Sort-Object { ($_ -split '  ', 2)[1] })
    $drift = @(Compare-Object $expected $actual | ForEach-Object { "{0} {1}" -f $_.SideIndicator, $_.InputObject })
    if ($drift.Count -gt 0) { throw "vendor/offline differs from SHA256SUMS.txt; rebuild without -PackageOnly.`n  $($drift -join "`n  ")" }
    Write-Step "Offline payload matches SHA256SUMS.txt ($($actual.Count) files)"
    # The payload must also match the lock (a CLI bump needs a full rebuild, not -PackageOnly).
    if (-not (Get-ChildItem -LiteralPath $wheelDir -Filter ("specify_cli-{0}-*.whl" -f $prereq.specifyCli.version))) {
        throw "vendor/offline has no specify_cli $($prereq.specifyCli.version) wheel (prerequisites.lock.json); rebuild without -PackageOnly."
    }
    New-OfflineZip
    return
}

foreach ($dir in @($uvDir, $pythonDir, $wheelDir)) { Remove-Tree $dir; New-Item -ItemType Directory -Path $dir -Force | Out-Null }

[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

# 1. uv standalone binary (pinned).
$uvZip = Join-Path ([IO.Path]::GetTempPath()) ("uv-{0}.zip" -f [guid]::NewGuid().ToString("N"))
$uvUrl = "https://github.com/astral-sh/uv/releases/download/{0}/{1}" -f $offline.uvVersion, $offline.uvAsset
Write-Step "Downloading uv $($offline.uvVersion)"
Invoke-WebRequest -Uri $uvUrl -OutFile $uvZip -UseBasicParsing
# Same check as build-offline-bundle.sh: the archive must match uv's published .sha256.
$uvSums = (Invoke-WebRequest -Uri "$uvUrl.sha256" -UseBasicParsing).Content
if ($uvSums -is [byte[]]) { $uvSums = [Text.Encoding]::ASCII.GetString($uvSums) }
$uvExpected = ([string]$uvSums).Trim().Split(" ")[0].ToLowerInvariant()
$uvActual = (Get-FileHash -LiteralPath $uvZip -Algorithm SHA256).Hash.ToLowerInvariant()
if ($uvExpected -notmatch '^[0-9a-f]{64}$' -or $uvExpected -ne $uvActual) {
    Remove-Item -LiteralPath $uvZip -Force
    throw "Checksum mismatch for $uvUrl (expected $uvExpected, got $uvActual)"
}
Expand-Archive -LiteralPath $uvZip -DestinationPath $uvDir -Force
Remove-Item -LiteralPath $uvZip -Force
$uv = Join-Path $uvDir "uv.exe"
if (-not (Test-Path -LiteralPath $uv)) { throw "uv.exe not found after extracting $uvUrl" }

# 2. Standalone CPython (so the target never downloads an interpreter).
Write-Step "Installing standalone Python $($offline.pythonVersion) into vendor/offline/python"
$env:UV_PYTHON_INSTALL_DIR = $pythonDir
try { Invoke-Checked $uv @("python", "install", $offline.pythonVersion, "--install-dir", $pythonDir, "--no-bin") }
finally { Remove-Item Env:UV_PYTHON_INSTALL_DIR -ErrorAction SilentlyContinue }
$python = Get-ChildItem -LiteralPath $pythonDir -Recurse -Filter python.exe -File | Select-Object -First 1
if (-not $python) { throw "python.exe not found under $pythonDir" }

# 3. Wheelhouse for specify-cli and all dependencies, pinned to the bundled interpreter/platform.
# The wheel set is pinned with hashes in requirements/offline-<platform>.txt (same files as build-offline-bundle.sh).
$requirementsPath = Join-Path $root ("requirements/offline-{0}.txt" -f $offline.wheelPlatform)
if ($RefreshRequirements -or -not (Test-Path -LiteralPath $requirementsPath)) {
    if (-not $RefreshRequirements) { throw "Missing $requirementsPath; run with -RefreshRequirements to create it." }
    Write-Step "Resolving $specSpec for $($offline.wheelPlatform) into $requirementsPath (review and commit it)"
    New-Item -ItemType Directory -Path (Split-Path $requirementsPath -Parent) -Force | Out-Null
    $specSpec | & $uv pip compile - --quiet --no-header --generate-hashes --python-platform x86_64-pc-windows-msvc `
        --python-version $offline.pythonVersion --only-binary ":all:" -o $requirementsPath
    if ($LASTEXITCODE -ne 0) { throw "uv pip compile failed for $specSpec." }
}
$pinPattern = '(?im)^specify[-_]cli==' + [regex]::Escape($prereq.specifyCli.version) + '(\s|$)'
if ((Get-Content -LiteralPath $requirementsPath -Raw) -notmatch $pinPattern) {
    throw "$requirementsPath does not pin $specSpec (prerequisites.lock.json); rerun with -RefreshRequirements."
}
Write-Step "Downloading wheels for $specSpec ($($offline.wheelPlatform), py$($offline.pythonVersion), hash-checked)"
Invoke-Checked $uv @("run", "--no-project", "--python", $python.FullName, "--with", "pip", "--",
    "python", "-m", "pip", "download", "--no-deps", "--require-hashes", "-r", $requirementsPath, "--dest", $wheelDir,
    "--only-binary=:all:", "--platform", $offline.wheelPlatform, "--python-version", $offline.pythonVersion, "--implementation", "cp")
if (-not (Get-ChildItem -LiteralPath $wheelDir -Filter "specify_cli-*.whl")) { throw "specify-cli wheel was not downloaded." }

# 4. Optional: re-snapshot pristine extension mirrors from their pinned tags.
$lock = Get-Content (Join-Path $root "extensions.lock.json") -Raw -Encoding UTF8 | ConvertFrom-Json
foreach ($ext in $lock.extensions) {
    if (-not ($ext.PSObject.Properties["mirror"] -and $ext.mirror)) { continue }
    $dest = Join-Path $root $ext.mirror
    if ((Test-Path -LiteralPath (Join-Path $dest "extension.yml")) -and -not $RefreshMirrors) { continue }
    # The snapshot must be the pinned commit with the pinned content; it replaces the old mirror
    # only after both checks pass.
    Write-Step "Mirroring $($ext.id) $($ext.ref)"
    $snapshot = Join-Path ([IO.Path]::GetTempPath()) ("full-speckit-mirror-{0}-{1}" -f $ext.id, [guid]::NewGuid().ToString("N"))
    try {
        Invoke-Checked "git" @("-c", "advice.detachedHead=false", "clone", "-q", "--depth", "1", "--branch", $ext.ref, $ext.repository, $snapshot)
        $cloned = (& git -C $snapshot rev-parse HEAD | Out-String).Trim()
        if ($ext.PSObject.Properties["commit"] -and $ext.commit -and $cloned -ne $ext.commit) {
            throw "Tag $($ext.ref) of $($ext.repository) now points to $cloned, but extensions.lock.json pins $($ext.commit) ($($ext.id))."
        }
        Remove-Tree (Join-Path $snapshot ".git")
        Assert-LockContent $ext $snapshot
        Remove-Tree $dest
        New-Item -ItemType Directory -Path (Split-Path $dest -Parent) -Force | Out-Null
        Copy-Item -LiteralPath $snapshot -Destination $dest -Recurse -Force
    }
    finally { Remove-Tree $snapshot }
}
foreach ($ext in $lock.extensions) {
    if ($ext.PSObject.Properties["bundled"] -and $ext.bundled) { continue }
    if ($ext.PSObject.Properties["onlineOnly"] -and $ext.onlineOnly) { continue }
    $dir = if ($ext.PSObject.Properties["source"] -and $ext.source) { $ext.source } else { $ext.mirror }
    if (-not $dir -or -not (Test-Path -LiteralPath (Join-Path (Join-Path $root $dir) "extension.yml"))) {
        throw "Extension '$($ext.id)' has no offline source; add a 'mirror' entry or rerun with -RefreshMirrors."
    }
}

# 5. Integrity manifest of the offline payload.
$manifest = Get-PayloadManifest
Set-Content -LiteralPath (Join-Path $offlineRoot "SHA256SUMS.txt") -Value $manifest -Encoding ascii

if ($SkipZip) { Write-Step "Offline payload ready in vendor/offline (zip skipped)"; return }

# 6. Validate and zip the starter.
New-OfflineZip
