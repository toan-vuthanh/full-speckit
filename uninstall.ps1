[CmdletBinding()]
param(
    # Remove the Full Speckit files from this project as well (see lib/remove_project.py).
    [string]$ProjectPath,
    # Keep the machine-level setup; only clean the project.
    [switch]$ProjectOnly,
    # With -ProjectPath: also remove .specify/harness/overrides.json.
    [switch]$Purge,
    # Also remove ~/.local/bin/uv.exe, uvx.exe and uvw.exe. bootstrap.ps1 copies uv there only
    # when none was installed; uv installed by WinGet or by you is not touched otherwise.
    [switch]$Uv,
    # Always uninstall the Spec Kit CLI uv tool (by default only when it runs on the bundled Python).
    [switch]$SpecifyCli,
    [switch]$DryRun,
    [Alias("h")]
    [switch]$Help
)

$ErrorActionPreference = "Stop"
$starterRoot = $PSScriptRoot

if ($Help) {
    Get-Help $MyInvocation.MyCommand.Path -Detailed
    Write-Output "Usage: .\uninstall.ps1 [-DryRun] [-Uv] [-SpecifyCli] [-ProjectPath DIR [-Purge] [-ProjectOnly]]"
    exit 0
}
if ($ProjectOnly -and -not $ProjectPath) { throw "-ProjectOnly needs -ProjectPath." }

function Invoke-Step([string]$Description, [scriptblock]$Action) {
    if ($DryRun) { Write-Output "DRY-RUN: $Description"; return }
    Write-Output $Description
    & $Action
}

if ($ProjectPath) {
    $python = $env:FULL_SPECKIT_PYTHON
    if (-not $python) {
        $candidate = Get-Command python -ErrorAction SilentlyContinue
        if (-not $candidate) { $candidate = Get-Command py -ErrorAction SilentlyContinue }
        if (-not $candidate) { throw "Python was not found; set FULL_SPECKIT_PYTHON to a Python 3.8+ interpreter." }
        $python = $candidate.Source
    }
    $arguments = @((Join-Path $starterRoot "lib/remove_project.py"), $ProjectPath)
    if ($Purge) { $arguments += "--purge" }
    if ($DryRun) { $arguments += "--dry-run" }
    & $python @arguments
    if ($LASTEXITCODE -ne 0) { throw "Project clean-up failed (exit $LASTEXITCODE)." }
}
if ($ProjectOnly) { exit 0 }

$pythonRoot = Join-Path $env:LOCALAPPDATA "FullSpeckit"
$localBin = Join-Path $env:USERPROFILE ".local\bin"

# Spec Kit CLI: its uv tool venv points at the bundled Python, so it goes with it.
$uvCommand = Get-Command uv -ErrorAction SilentlyContinue
$uvPath = if ($uvCommand) { $uvCommand.Source } elseif (Test-Path -LiteralPath (Join-Path $localBin "uv.exe")) { Join-Path $localBin "uv.exe" } else { $null }
if ($uvPath) {
    $toolDir = (& $uvPath tool dir 2>$null | Out-String).Trim()
    $cliDir = if ($toolDir) { Join-Path $toolDir "specify-cli" } else { $null }
    if ($cliDir -and (Test-Path -LiteralPath $cliDir)) {
        $cfg = Join-Path $cliDir "pyvenv.cfg"
        $onBundledPython = (Test-Path -LiteralPath $cfg) -and ((Get-Content -LiteralPath $cfg -Raw).IndexOf($pythonRoot, [StringComparison]::OrdinalIgnoreCase) -ge 0)
        if ($SpecifyCli -or $onBundledPython) {
            Invoke-Step "Uninstalling the Spec Kit CLI (uv tool specify-cli)" {
                & $uvPath tool uninstall specify-cli
                if ($LASTEXITCODE -ne 0) { throw "uv tool uninstall specify-cli failed (exit $LASTEXITCODE)." }
            }
        }
    }
}

if (Test-Path -LiteralPath $pythonRoot) {
    Invoke-Step "Removing $pythonRoot" { Remove-Item -LiteralPath $pythonRoot -Recurse -Force }
}

if ($Uv) {
    foreach ($name in @("uv.exe", "uvx.exe", "uvw.exe")) {
        $path = Join-Path $localBin $name
        if (Test-Path -LiteralPath $path) {
            Invoke-Step "Removing $path" { Remove-Item -LiteralPath $path -Force }
        }
    }
}

if ($DryRun) {
    Write-Output "Dry run completed; nothing was changed."
}
else {
    Write-Output "Full Speckit was removed from this machine."
}
if (-not $Uv) {
    Write-Output "uv was kept (it may be used by other tools); rerun with -Uv to remove the copy in $localBin."
}
Write-Output "Git, uv and agent CLIs installed with WinGet are not removed; use 'winget uninstall' for those."
