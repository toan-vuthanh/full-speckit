[CmdletBinding()]
param(
    [string]$OutputPath,
    [switch]$RefreshMirrors,
    [switch]$SkipZip,
    [switch]$PackageOnly,
    [Alias("h")]
    [switch]$Help
)

# Maintainer script, run on a machine WITH internet access. It fills vendor/offline/
# (uv binary, standalone Python, specify-cli wheelhouse) and optionally refreshes
# vendor/mirror/extensions, then zips the whole starter so it installs air-gapped:
#   .\bootstrap.ps1 -Offline ...   (or .\install.ps1 -Offline ... when specify is already installed)

$ErrorActionPreference = "Stop"
$root = $PSScriptRoot

if ($Help) {
    Get-Content $PSCommandPath -TotalCount 13 | Select-Object -Skip 9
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
    # SHA256SUMS.txt lines for vendor/offline (python/ is excluded, as bootstrap expects).
    Get-ChildItem -LiteralPath $offlineRoot -Recurse -File |
        Where-Object { $_.FullName -notlike "*\python\*" -and $_.Name -ne "SHA256SUMS.txt" } |
        Sort-Object FullName |
        ForEach-Object { "{0}  {1}" -f (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.ToLower(), $_.FullName.Substring($offlineRoot.Length + 1).Replace('\', '/') }
}

function New-OfflineZip {
    # Validates the starter, then zips it (without git metadata, maintainer state or caches).
    & (Join-Path $root "checks/validate-bundle.ps1") -StarterPath $root
    if ($LASTEXITCODE -ne 0) { throw "Bundle validation failed; fix it before packaging." }
    $version = (Get-Content (Join-Path $root "VERSION") -Raw).Trim()
    $zipPath = $OutputPath
    if (-not $zipPath) { $zipPath = Join-Path $root ("dist/full-speckit-offline-{0}-{1}.zip" -f $version, $offline.wheelPlatform) }
    $zipPath = [IO.Path]::GetFullPath($zipPath)
    New-Item -ItemType Directory -Path (Split-Path $zipPath -Parent) -Force | Out-Null
    if (Test-Path -LiteralPath $zipPath) { Remove-Item -LiteralPath $zipPath -Force }
    $staging = Join-Path ([IO.Path]::GetTempPath()) ("full-speckit-offline-{0}" -f [guid]::NewGuid().ToString("N"))
    try {
        $exclude = @(".git", "dist", ".upgrade-backup", ".install-cache", ".pytest_cache")
        New-Item -ItemType Directory -Path $staging | Out-Null
        Get-ChildItem -LiteralPath $root -Force | Where-Object { $exclude -notcontains $_.Name } |
            ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination $staging -Recurse -Force }
        # The macOS payload (build-offline-bundle.sh) ships in its own zip.
        Remove-Tree (Join-Path $staging "vendor/offline-macos")
        # Python caches anywhere, including the bundled interpreter (it rebuilds them; python/ is not checksummed).
        Get-ChildItem -LiteralPath $staging -Recurse -Directory -Force |
            Where-Object { $_.Name -in @("__pycache__", ".pytest_cache") } |
            Sort-Object { $_.FullName.Length } -Descending | ForEach-Object { Remove-Tree $_.FullName }
        # CPython debug symbols (*.pdb) are not needed at runtime; python/ is not checksummed.
        Get-ChildItem -LiteralPath (Join-Path $staging "vendor") -Recurse -File -Filter "*.pdb" -Force |
            ForEach-Object { Remove-Item -LiteralPath $_.FullName -Force }
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        [IO.Compression.ZipFile]::CreateFromDirectory($staging, $zipPath, [IO.Compression.CompressionLevel]::Optimal, $false)
    }
    finally { Remove-Tree $staging }
    $hash = (Get-FileHash -LiteralPath $zipPath -Algorithm SHA256).Hash.ToLower()
    Set-Content -LiteralPath "$zipPath.sha256" -Value ("{0}  {1}" -f $hash, (Split-Path $zipPath -Leaf)) -Encoding ascii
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
Write-Step "Downloading wheels for $specSpec ($($offline.wheelPlatform), py$($offline.pythonVersion))"
Invoke-Checked $uv @("run", "--no-project", "--python", $python.FullName, "--with", "pip", "--",
    "python", "-m", "pip", "download", $specSpec, "--dest", $wheelDir,
    "--only-binary=:all:", "--platform", $offline.wheelPlatform, "--python-version", $offline.pythonVersion)
if (-not (Get-ChildItem -LiteralPath $wheelDir -Filter "specify_cli-*.whl")) { throw "specify-cli wheel was not downloaded." }

# 4. Optional: re-snapshot pristine extension mirrors from their pinned tags.
$lock = Get-Content (Join-Path $root "extensions.lock.json") -Raw -Encoding UTF8 | ConvertFrom-Json
foreach ($ext in $lock.extensions) {
    if (-not ($ext.PSObject.Properties["mirror"] -and $ext.mirror)) { continue }
    $dest = Join-Path $root $ext.mirror
    if ((Test-Path -LiteralPath (Join-Path $dest "extension.yml")) -and -not $RefreshMirrors) { continue }
    Write-Step "Mirroring $($ext.id) $($ext.ref)"
    Remove-Tree $dest
    Invoke-Checked "git" @("-c", "advice.detachedHead=false", "clone", "-q", "--depth", "1", "--branch", $ext.ref, $ext.repository, $dest)
    Remove-Tree (Join-Path $dest ".git")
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
