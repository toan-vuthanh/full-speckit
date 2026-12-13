[CmdletBinding()]
param(
    [string]$TargetPath = ".",
    [ValidateSet("lean-delivery", "new-project", "brownfield-maintenance", "jira-support", "full-governed")]
    [string]$Profile = "full-governed",
    [ValidateSet("claude", "copilot", "codex")]
    [string]$Integration = "codex",
    [string]$SpecifyVersion,
    [switch]$SkipInit,
    [switch]$Force,
    [switch]$ReinstallExtensions,
    [switch]$SwitchIntegration,
    [switch]$DryRun,
    [switch]$Offline,
    [switch]$SkipAgents,
    [switch]$SkipWorkflows,
    [switch]$PrerequisitesOnly,
    [switch]$ConfigureJira,
    [string]$JiraUrl,
    [string]$JiraProjectKey,
    [string]$McpServerName = "atlassian",
    [string]$McpAtlassianVersion = "0.21.0",
    [switch]$ReplaceMcpServer,
    [switch]$NoBanner,
    [Alias("h")]
    [switch]$Help
)

$ErrorActionPreference = "Stop"
$starterRoot = $PSScriptRoot

function Show-BootstrapHelp {
    Write-Host @"
Full Speckit Starter - bootstrap

Usage:
  .\bootstrap.ps1 [-TargetPath <path>] [-Profile <name>] [-Integration <agent>] [options]

Bootstrap installs/verifies Git, uv and Spec Kit, then delegates project setup
to install.ps1.

Core options:
  -TargetPath <path>         Project folder. Default: current folder.
  -Profile <name>            Extension profile. Default: full-governed.
                             Values: lean-delivery, new-project,
                             brownfield-maintenance, jira-support,
                             full-governed.
  -Integration <agent>       Values: claude, copilot, codex. Default: codex.
  -SpecifyVersion <version>  Override the Spec Kit version pinned by the bundle.
  -PrerequisitesOnly         Verify/install prerequisites, then stop.
  -SkipInit                  Do not run 'specify init'.
  -Force                     Allow initialization in a non-empty project.
  -ReinstallExtensions       Reinstall pinned extensions even when present.
  -SwitchIntegration         Switch an initialized project to the selected agent.
  -DryRun                    Print planned actions without changing the system.
  -Offline                   Install from the bundled vendor/offline payload (uv, Python, wheels) and
                             vendor/ extension mirrors; never uses WinGet, PyPI or GitHub.
  -SkipAgents                Do not install the profile's flow and role agents.
  -SkipWorkflows             Do not install the profile bundle (preset, workflows, overlay).
  -NoBanner                  Do not display the Full Speckit banner.

Jira options:
  -ConfigureJira             Configure the Atlassian MCP server.
  -JiraUrl <url>             Jira Data Center/Cloud URL.
  -JiraProjectKey <key>      Default Jira project key.
  -McpServerName <name>      MCP registration name. Default: atlassian.
  -McpAtlassianVersion <ver> Pinned mcp-atlassian version. Default: 0.21.0.
  -ReplaceMcpServer          Replace an existing MCP registration with this name.

Help:
  -Help, -h                  Show this help and exit without changing the system.

Examples:
  .\bootstrap.ps1 -TargetPath "C:\working\customer-app" -Profile full-governed -Integration codex
  .\bootstrap.ps1 -TargetPath "C:\working\legacy-app" -Profile brownfield-maintenance -Integration claude -Force
  .\bootstrap.ps1 -PrerequisitesOnly
  .\bootstrap.ps1 -TargetPath "." -Profile full-governed -Integration codex -DryRun
"@
}

if ($Help) {
    Show-BootstrapHelp
    return
}
$prerequisiteLockPath = Join-Path $starterRoot "prerequisites.lock.json"
$installerPath = Join-Path $starterRoot "install.ps1"
$bannerPath = Join-Path $starterRoot "branding/banner.ps1"
if (-not $NoBanner) {
    if (-not (Test-Path -LiteralPath $bannerPath)) { throw "Full Speckit banner file is missing. Re-extract the bundle and try again." }
    . $bannerPath
    $bundleVersion = (Get-Content (Join-Path $starterRoot "VERSION") -Raw).Trim()
    Show-StarterBanner -EntryPoint ".\bootstrap.ps1" -Version $bundleVersion
}

function Write-Step([string]$Message) {
    Write-Host ("[Full Speckit bootstrap] {0}" -f $Message) -ForegroundColor Cyan
}

function Test-PayloadFileSkipped([string]$RelativePath) {
    # Files the payload manifest leaves out (same rule as Get-PayloadManifest in build-offline-bundle.ps1).
    $segments = $RelativePath.Replace('\', '/').Split('/')
    $name = $segments[-1]
    return ($RelativePath.Replace('\', '/') -eq "SHA256SUMS.txt") -or ($name -eq ".DS_Store") -or
        ($name -like "*.pdb") -or ($segments -contains "__pycache__")
}

function Get-PayloadPythonStamp([string]$PayloadRoot) {
    # Fingerprint of the bundled interpreter: the SHA256SUMS.txt lines under python/.
    $lines = @(Get-Content -LiteralPath (Join-Path $PayloadRoot "SHA256SUMS.txt") -Encoding ascii | Where-Object { $_ -match '^[0-9a-fA-F]{64}  python/' } | Sort-Object)
    if ($lines.Count -eq 0) { throw "SHA256SUMS.txt does not cover python/. Rebuild the offline zip with the current build-offline-bundle.ps1 (older zips did not checksum python/)." }
    $bytes = [Text.Encoding]::UTF8.GetBytes(($lines -join "`n"))
    $sha = [Security.Cryptography.SHA256]::Create()
    try { return ([BitConverter]::ToString($sha.ComputeHash($bytes)) -replace '-', '').ToLowerInvariant() }
    finally { $sha.Dispose() }
}

function Test-OfflinePayload([string]$PayloadRoot) {
    # Verifies vendor/offline against SHA256SUMS.txt written by build-offline-bundle.ps1.
    # The manifest covers every file, the bundled CPython included; only interpreter caches
    # (__pycache__) and debug symbols (*.pdb) are skipped. Unlisted files are rejected too:
    # uv resolves wheels from the folder, so an extra wheel would be used.
    $sumsFile = Join-Path $PayloadRoot "SHA256SUMS.txt"
    if (-not (Test-Path -LiteralPath $sumsFile -PathType Leaf)) {
        throw "Offline payload has no SHA256SUMS.txt. Use the offline zip built by build-offline-bundle.ps1."
    }
    $rootFull = [IO.Path]::GetFullPath($PayloadRoot).TrimEnd('\', '/') + [IO.Path]::DirectorySeparatorChar
    $expected = @{}
    $lineNumber = 0
    foreach ($line in Get-Content -LiteralPath $sumsFile -Encoding ascii) {
        $lineNumber++
        if (-not $line.Trim()) { continue }
        if ($line -notmatch '^([0-9a-fA-F]{64})  (.+)$') {
            throw "SHA256SUMS.txt line $lineNumber is malformed."
        }
        $relative = $Matches[2].Trim()
        $full = [IO.Path]::GetFullPath((Join-Path $PayloadRoot $relative))
        if (-not $full.StartsWith($rootFull, [StringComparison]::OrdinalIgnoreCase)) {
            throw "SHA256SUMS.txt line $lineNumber points outside the payload: $relative"
        }
        $expected[$full.ToLowerInvariant()] = @{ Hash = $Matches[1].ToLowerInvariant(); Relative = $relative; Full = $full }
    }
    if ($expected.Count -eq 0) { throw "SHA256SUMS.txt is empty." }

    $problems = New-Object System.Collections.Generic.List[string]
    foreach ($entry in $expected.Values) {
        if (-not (Test-Path -LiteralPath $entry.Full -PathType Leaf)) {
            $problems.Add("missing: $($entry.Relative)")
            continue
        }
        $actual = (Get-FileHash -LiteralPath $entry.Full -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($actual -ne $entry.Hash) { $problems.Add("checksum mismatch: $($entry.Relative)") }
    }
    Get-ChildItem -LiteralPath $PayloadRoot -Recurse -File -Force |
        Where-Object { -not (Test-PayloadFileSkipped $_.FullName.Substring($rootFull.Length)) } |
        ForEach-Object {
            if (-not $expected.ContainsKey($_.FullName.ToLowerInvariant())) {
                $problems.Add("not in SHA256SUMS.txt: $($_.FullName.Substring($rootFull.Length).Replace('\', '/'))")
            }
        }
    if ($problems.Count -gt 0) {
        $shown = ($problems | Select-Object -First 10) -join "`n  "
        $more = if ($problems.Count -gt 10) { "`n  ... and $($problems.Count - 10) more" } else { "" }
        throw "Offline payload failed integrity verification:`n  $shown$more`nRe-extract the offline zip or rebuild it with build-offline-bundle.ps1."
    }
    Write-Step "Offline payload verified: $($expected.Count) files match SHA256SUMS.txt"
}

function Write-Plan([string]$Command, [string[]]$Arguments) {
    Write-Host ("  DRY-RUN: {0} {1}" -f $Command, ($Arguments -join " "))
}

function Invoke-Native([string]$Command, [string[]]$Arguments) {
    $previousErrorActionPreference = $ErrorActionPreference
    $nativePreferenceExists = Test-Path Variable:PSNativeCommandUseErrorActionPreference
    if ($nativePreferenceExists) {
        $previousNativePreference = $PSNativeCommandUseErrorActionPreference
    }
    try {
        $ErrorActionPreference = "Continue"
        if ($nativePreferenceExists) {
            $PSNativeCommandUseErrorActionPreference = $false
        }
        $nativeOutput = & $Command @Arguments 2>&1
        $nativeExitCode = $LASTEXITCODE
    }
    finally {
        $ErrorActionPreference = $previousErrorActionPreference
        if ($nativePreferenceExists) {
            $PSNativeCommandUseErrorActionPreference = $previousNativePreference
        }
    }
    foreach ($nativeLine in @($nativeOutput)) {
        if ($nativeLine -is [Management.Automation.ErrorRecord]) {
            Write-Host $nativeLine.Exception.Message
        }
        else {
            Write-Host $nativeLine
        }
    }
    if ($nativeExitCode -ne 0) {
        throw "Command failed: $Command $($Arguments -join ' ')"
    }
}

function Get-NativeOutput([string]$Command, [string[]]$Arguments) {
    $previousErrorActionPreference = $ErrorActionPreference
    $nativePreferenceExists = Test-Path Variable:PSNativeCommandUseErrorActionPreference
    if ($nativePreferenceExists) {
        $previousNativePreference = $PSNativeCommandUseErrorActionPreference
    }
    try {
        $ErrorActionPreference = "Continue"
        if ($nativePreferenceExists) {
            $PSNativeCommandUseErrorActionPreference = $false
        }
        $nativeOutput = & $Command @Arguments 2>&1
        $nativeExitCode = $LASTEXITCODE
    }
    finally {
        $ErrorActionPreference = $previousErrorActionPreference
        if ($nativePreferenceExists) {
            $PSNativeCommandUseErrorActionPreference = $previousNativePreference
        }
    }
    if ($nativeExitCode -ne 0) {
        return $null
    }
    return (@($nativeOutput) | ForEach-Object {
        if ($_ -is [Management.Automation.ErrorRecord]) { $_.Exception.Message } else { $_.ToString() }
    }) -join [Environment]::NewLine
}

function Refresh-ProcessPath {
    $machinePath = [Environment]::GetEnvironmentVariable("Path", "Machine")
    $userPath = [Environment]::GetEnvironmentVariable("Path", "User")
    $allPaths = @(($env:Path, $machinePath, $userPath) | Where-Object { $_ } | ForEach-Object { $_ -split ";" }) |
        ForEach-Object { $_.Trim() } |
        Where-Object { $_ } |
        Select-Object -Unique
    $env:Path = $allPaths -join ";"
}

function Add-PathCandidate([string]$ExecutablePath) {
    if (-not $ExecutablePath -or -not (Test-Path -LiteralPath $ExecutablePath)) { return }
    $directory = Split-Path $ExecutablePath -Parent
    $pathParts = @($env:Path -split ";")
    if ($directory -notin $pathParts) {
        $env:Path = "$directory;$env:Path"
    }
}

function Find-Git {
    Refresh-ProcessPath
    Add-PathCandidate (Join-Path $env:LOCALAPPDATA "Programs\Git\cmd\git.exe")
    Add-PathCandidate (Join-Path $env:ProgramFiles "Git\cmd\git.exe")
    return Get-Command git -ErrorAction SilentlyContinue
}

function Find-Uv {
    Refresh-ProcessPath
    Add-PathCandidate (Join-Path $env:USERPROFILE ".local\bin\uv.exe")
    Add-PathCandidate (Join-Path $env:LOCALAPPDATA "Microsoft\WinGet\Links\uv.exe")
    return Get-Command uv -ErrorAction SilentlyContinue
}

function Add-UvToolBinToPath([string]$UvCommand) {
    if (-not $UvCommand) { return }
    $toolBin = (Get-NativeOutput $UvCommand @("tool", "dir", "--bin"))
    if ($toolBin) {
        $toolBin = $toolBin.Trim()
        Add-PathCandidate (Join-Path $toolBin "specify.exe")
    }
    Add-PathCandidate (Join-Path $env:USERPROFILE ".local\bin\specify.exe")
}

function Install-WithWinget([string]$PackageId, [string]$DisplayName) {
    $winget = Get-Command winget -ErrorAction SilentlyContinue
    if (-not $winget) {
        if ($DryRun) {
            Write-Warning "WinGet is unavailable; install Microsoft App Installer before the planned $DisplayName installation."
            return
        }
        throw "Cannot install $DisplayName automatically because WinGet is unavailable. Install WinGet/App Installer, then rerun bootstrap.ps1."
    }
    $arguments = @(
        "install", "--id", $PackageId, "--exact", "--silent",
        "--accept-package-agreements", "--accept-source-agreements"
    )
    if ($DryRun) {
        Write-Plan $winget.Source $arguments
        return
    }
    Write-Step "Installing $DisplayName with WinGet"
    Invoke-Native $winget.Source $arguments
    Refresh-ProcessPath
}

if (-not (Test-Path -LiteralPath $prerequisiteLockPath) -or -not (Test-Path -LiteralPath $installerPath)) {
    throw "Starter bootstrap files are incomplete. Re-extract the bundle and try again."
}

$prerequisites = Get-Content -LiteralPath $prerequisiteLockPath -Raw | ConvertFrom-Json
$specifyVersionWasExplicit = $PSBoundParameters.ContainsKey("SpecifyVersion")
if (-not $SpecifyVersion) {
    $SpecifyVersion = $prerequisites.specifyCli.version
}
if ([version]$SpecifyVersion -lt [version]$prerequisites.specifyCli.minimumVersion) {
    throw "SpecifyVersion $SpecifyVersion is below the bundle minimum $($prerequisites.specifyCli.minimumVersion)."
}

$prerequisitesReady = $true

$offlinePayload = $null
if ($Offline) {
    if (-not $prerequisites.offline) { throw "prerequisites.lock.json has no 'offline' block." }
    $offlinePayload = Join-Path $starterRoot $prerequisites.offline.payload
    foreach ($required in @("uv/uv.exe", "python", "wheels")) {
        if (-not (Test-Path -LiteralPath (Join-Path $offlinePayload $required))) {
            throw "Offline payload is incomplete ($required missing in $offlinePayload). Use the offline zip built by build-offline-bundle.ps1."
        }
    }
    if ($specifyVersionWasExplicit -and $SpecifyVersion -ne $prerequisites.specifyCli.version) {
        throw "Offline payload only contains Spec Kit CLI $($prerequisites.specifyCli.version)."
    }
    # Read-only, so it also runs under -DryRun.
    Test-OfflinePayload $offlinePayload
    Write-Step "Offline mode: using bundled payload $offlinePayload"
}

$git = Find-Git
if (-not $git -and $Offline) {
    Write-Warning "Git was not found. Offline installs do not need it; install Git later for day-to-day work."
}
elseif (-not $git) {
    Install-WithWinget $prerequisites.git.wingetId "Git"
    if ($DryRun) {
        $prerequisitesReady = $false
    }
    else {
        $git = Find-Git
        if (-not $git) { throw "Git installation completed, but git.exe is not available on PATH. Open a new PowerShell window and rerun bootstrap.ps1." }
    }
}
else {
    Write-Step "Git detected: $($git.Source)"
}

$uv = Find-Uv
if (-not $uv -and $Offline) {
    $uvBin = Join-Path $env:USERPROFILE ".local\bin"
    if ($DryRun) { Write-Plan "copy" @((Join-Path $offlinePayload "uv\*.exe"), $uvBin) }
    else {
        Write-Step "Installing bundled uv $($prerequisites.offline.uvVersion) into $uvBin"
        New-Item -ItemType Directory -Path $uvBin -Force | Out-Null
        Copy-Item -Path (Join-Path $offlinePayload "uv\*.exe") -Destination $uvBin -Force
        $uv = Find-Uv
        if (-not $uv) { throw "Bundled uv was copied to $uvBin but is not runnable." }
    }
}
elseif (-not $uv) {
    Install-WithWinget $prerequisites.uv.wingetId "uv"
    if ($DryRun) {
        $prerequisitesReady = $false
    }
    else {
        $uv = Find-Uv
        if (-not $uv) { throw "uv installation completed, but uv.exe is not available on PATH. Open a new PowerShell window and rerun bootstrap.ps1." }
    }
}
else {
    Write-Step "uv detected: $($uv.Source)"
}

$specify = Get-Command specify -ErrorAction SilentlyContinue
$installedSpecifyVersion = $null
if ($specify) {
    $versionOutput = Get-NativeOutput $specify.Source @("--version")
    if ($versionOutput -match '(\d+\.\d+\.\d+)') {
        $installedSpecifyVersion = [version]$Matches[1]
    }
}

$minimumSpecifyVersion = [version]$prerequisites.specifyCli.minimumVersion
$requestedSpecifyVersion = [version]$SpecifyVersion
$shouldInstallSpecify = (-not $installedSpecifyVersion) -or
    ($installedSpecifyVersion -lt $minimumSpecifyVersion) -or
    ($specifyVersionWasExplicit -and $installedSpecifyVersion -ne $requestedSpecifyVersion)
if ($shouldInstallSpecify) {
    $packageSpec = "{0}=={1}" -f $prerequisites.specifyCli.package, $SpecifyVersion
    $uvCommand = if ($uv) { $uv.Source } else { "uv" }
    $arguments = @("tool", "install", "--force", $packageSpec)
    # Same dependency set as the offline payload (requirements/offline-<platform>.txt, with hashes),
    # online too, unless another CLI version was requested.
    $constraintsPath = Join-Path $starterRoot ("requirements/offline-{0}.txt" -f $prerequisites.offline.wheelPlatform)
    if ((Test-Path -LiteralPath $constraintsPath) -and $SpecifyVersion -eq $prerequisites.specifyCli.version) {
        $arguments += @("--constraints", $constraintsPath)
    }
    if ($Offline) {
        # Copy the standalone interpreter to a stable per-user location: the tool venv
        # keeps pointing at it after the extracted bundle folder is deleted.
        # Keyed on the full interpreter build (cpython-3.12.13-...), and re-copied when the copy
        # does not come from this payload, so a patch release or a tampered copy is replaced.
        $payloadPython = Get-ChildItem -LiteralPath (Join-Path $offlinePayload "python") -Directory | Sort-Object Name | Select-Object -First 1
        if (-not $payloadPython) { throw "Offline payload has no Python in $offlinePayload\python." }
        $pythonHome = Join-Path $env:LOCALAPPDATA ("FullSpeckit\{0}" -f $payloadPython.Name)
        $pythonStamp = Get-PayloadPythonStamp $offlinePayload
        $stampPath = Join-Path $pythonHome ".full-speckit-payload.sha256"
        $pythonCurrent = (Test-Path -LiteralPath $stampPath) -and ((Get-Content -LiteralPath $stampPath -Raw).Trim() -eq $pythonStamp)
        if (-not $DryRun -and -not $pythonCurrent) {
            Write-Step "Installing bundled Python $($payloadPython.Name) into $pythonHome"
            if (Test-Path -LiteralPath $pythonHome) { Remove-Item -LiteralPath $pythonHome -Recurse -Force }
            New-Item -ItemType Directory -Path $pythonHome -Force | Out-Null
            Copy-Item -Path (Join-Path $payloadPython.FullName "*") -Destination $pythonHome -Recurse -Force
            [IO.File]::WriteAllText($stampPath, $pythonStamp)
        }
        $pythonExe = Get-ChildItem -LiteralPath $pythonHome -Recurse -Filter python.exe -File -ErrorAction SilentlyContinue | Select-Object -First 1
        $pythonPath = if ($pythonExe) { $pythonExe.FullName } else { Join-Path $pythonHome "python.exe" }
        $arguments += @("--offline", "--no-index", "--find-links", (Join-Path $offlinePayload "wheels"), "--python", $pythonPath)
    }
    if ($DryRun) {
        Write-Plan $uvCommand $arguments
        $prerequisitesReady = $false
    }
    else {
        Write-Step "Installing Spec Kit CLI $SpecifyVersion"
        Invoke-Native $uvCommand $arguments
        Add-UvToolBinToPath $uvCommand
        $specify = Get-Command specify -ErrorAction SilentlyContinue
        if (-not $specify) { throw "Spec Kit installation completed, but specify.exe is not available on PATH. Open a new PowerShell window and rerun bootstrap.ps1." }
        $versionOutput = Get-NativeOutput $specify.Source @("--version")
        if ($versionOutput -notmatch '(\d+\.\d+\.\d+)') { throw "Cannot determine the installed Spec Kit CLI version." }
        $installedSpecifyVersion = [version]$Matches[1]
        if ($installedSpecifyVersion -lt $minimumSpecifyVersion) {
            throw "Spec Kit CLI $minimumSpecifyVersion+ is required; found $installedSpecifyVersion."
        }
        if ($specifyVersionWasExplicit -and $installedSpecifyVersion -ne $requestedSpecifyVersion) {
            throw "Requested Spec Kit CLI $requestedSpecifyVersion, but found $installedSpecifyVersion after installation."
        }
    }
}
elseif ($installedSpecifyVersion -gt [version]$SpecifyVersion) {
    Write-Step "Spec Kit CLI $installedSpecifyVersion detected (newer than pinned bootstrap version $SpecifyVersion)"
}
else {
    Write-Step "Spec Kit CLI $installedSpecifyVersion detected"
}

switch ($Integration) {
    "claude" {
        if (-not (Get-Command claude -ErrorAction SilentlyContinue)) {
            Write-Warning "Claude Code CLI was not found. Project setup can continue; install it later with: winget install Anthropic.ClaudeCode"
        }
    }
    "copilot" {
        Write-Step "GitHub Copilot selected; use VS Code with the GitHub Copilot extension or Copilot CLI."
    }
    "codex" {
        if (-not (Get-Command codex -ErrorAction SilentlyContinue)) {
            Write-Warning "Codex CLI was not found. Project setup can continue, but automatic Jira MCP registration requires it."
        }
    }
}

if ($ConfigureJira) {
    $requiredAgentCommand = switch ($Integration) {
        "claude" { "claude" }
        "codex" { "codex" }
        default { $null }
    }
    if ($requiredAgentCommand -and -not (Get-Command $requiredAgentCommand -ErrorAction SilentlyContinue)) {
        if ($DryRun) {
            Write-Warning "$requiredAgentCommand is required for automatic Jira MCP registration with the selected integration."
        }
        else {
            throw "$requiredAgentCommand is required for -ConfigureJira with integration '$Integration'. Install it, or rerun without -ConfigureJira."
        }
    }
}

if ($PrerequisitesOnly) {
    if ($DryRun -and -not $prerequisitesReady) {
        Write-Host "Prerequisite dry-run completed; no system changes were made." -ForegroundColor Yellow
    }
    else {
        Write-Host "Prerequisites are ready." -ForegroundColor Green
    }
    return
}

if ($DryRun -and -not $prerequisitesReady) {
    Write-Plan $installerPath @("-TargetPath", $TargetPath, "-Profile", $Profile, "-Integration", $Integration, "-DryRun")
    Write-Host "Bootstrap dry-run completed; the project installer was not executed because prerequisite installation was only simulated." -ForegroundColor Yellow
    return
}

$installArguments = @{
    SkipBanner = $true
    TargetPath = $TargetPath
    Profile = $Profile
    Integration = $Integration
    McpServerName = $McpServerName
    McpAtlassianVersion = $McpAtlassianVersion
}
if ($SkipInit) { $installArguments.SkipInit = $true }
if ($Force) { $installArguments.Force = $true }
if ($ReinstallExtensions) { $installArguments.ReinstallExtensions = $true }
if ($SwitchIntegration) { $installArguments.SwitchIntegration = $true }
if ($DryRun) { $installArguments.DryRun = $true }
if ($Offline) { $installArguments.Offline = $true }
if ($SkipAgents) { $installArguments.SkipAgents = $true }
if ($SkipWorkflows) { $installArguments.SkipWorkflows = $true }
if ($ConfigureJira) { $installArguments.ConfigureJira = $true }
if ($JiraUrl) { $installArguments.JiraUrl = $JiraUrl }
if ($JiraProjectKey) { $installArguments.JiraProjectKey = $JiraProjectKey }
if ($ReplaceMcpServer) { $installArguments.ReplaceMcpServer = $true }

Write-Step "Running the customer starter installer"
& $installerPath @installArguments

