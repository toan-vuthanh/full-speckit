[CmdletBinding()]
param(
    [string]$TargetPath = ".",
    [ValidateSet("lean-delivery", "new-project", "brownfield-maintenance", "jira-support", "full-governed")]
    [string]$Profile = "full-governed",
    [ValidateSet("claude", "copilot", "codex")]
    [string]$Integration = "codex",
    [switch]$SkipInit,
    [switch]$Force,
    [switch]$ReinstallExtensions,
    [switch]$SwitchIntegration,
    [switch]$DryRun,
    [switch]$Offline,
    [switch]$SkipAgents,
    [switch]$SkipWorkflows,
    [switch]$ConfigureJira,
    [string]$JiraUrl,
    [string]$JiraProjectKey,
    [string]$McpServerName = "atlassian",
    [string]$McpAtlassianVersion = "0.21.0",
    [switch]$ReplaceMcpServer,
    [switch]$SkipBanner,
    [Alias("h")]
    [switch]$Help
)

$ErrorActionPreference = "Stop"
$starterRoot = $PSScriptRoot

function Show-InstallerHelp {
    Write-Host @"
Full Speckit Starter - installer

Usage:
  .\install.ps1 [-TargetPath <path>] [-Profile <name>] [-Integration <agent>] [options]

Core options:
  -TargetPath <path>         Project folder. Default: current folder.
  -Profile <name>            Extension profile. Default: full-governed.
                             Values: lean-delivery, new-project,
                             brownfield-maintenance, jira-support,
                             full-governed.
  -Integration <agent>       AI agent integration. Default: codex.
                             Values: claude, copilot, codex.
  -SkipInit                  Do not run 'specify init'.
  -Force                     Allow initialization in a non-empty project.
  -ReinstallExtensions       Reinstall pinned extensions even when present.
  -SwitchIntegration         Switch an initialized project to the selected agent.
  -DryRun                    Print planned actions without changing the project.
  -Offline                   Never contact the network; install extensions only from vendor/ (fails if a mirror is missing).
  -SkipAgents                Do not install the profile's flow and role agents.
  -SkipWorkflows             Do not install the profile bundle (governance preset,
                             full-speckit-delivery workflow, overlay, bugfix/assess).
  -SkipBanner               Do not display the Full Speckit banner.

Jira options:
  -ConfigureJira             Configure the Atlassian MCP server.
  -JiraUrl <url>             Jira Data Center/Cloud URL.
  -JiraProjectKey <key>      Default Jira project key.
  -McpServerName <name>      MCP registration name. Default: atlassian.
  -McpAtlassianVersion <ver> Pinned mcp-atlassian version. Default: 0.21.0.
  -ReplaceMcpServer          Replace an existing MCP registration with this name.

Help:
  -Help, -h                  Show this help and exit without installing anything.

Examples:
  .\install.ps1 -TargetPath "C:\working\customer-app" -Profile new-project -Integration codex
  .\install.ps1 -TargetPath "C:\working\legacy-app" -Profile brownfield-maintenance -Integration claude -Force
  .\install.ps1 -TargetPath "." -Profile jira-support -Integration copilot -ConfigureJira -JiraUrl "https://jira.example.com" -JiraProjectKey "PROJ"
  .\install.ps1 -TargetPath "." -Profile full-governed -Integration codex -DryRun
"@
}

if ($Help) {
    Show-InstallerHelp
    return
}
# Everything printed from here on also goes to a log, kept in the project as
# .specify/full-speckit/install.log (not committed) for support.
$installLog = $null
if (-not $DryRun) {
    $installLog = Join-Path ([IO.Path]::GetTempPath()) ("full-speckit-install-{0}.log" -f [guid]::NewGuid().ToString("N"))
    try { Start-Transcript -LiteralPath $installLog | Out-Null } catch { $installLog = $null }
}
trap {
    if ($installLog) { try { Stop-Transcript | Out-Null } catch { Write-Verbose "Transcript already stopped." } }
    Write-Host "Full Speckit install stopped: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host "Fix the problem above and rerun the same command: it skips what is already installed."
    if ($installLog) { Write-Host "Log: $installLog" }
    break
}
$lockPath = Join-Path $starterRoot "extensions.lock.json"
$profilePath = Join-Path $starterRoot ("profiles/{0}.txt" -f $Profile)
$bannerPath = Join-Path $starterRoot "branding/banner.ps1"
$manifestLibraryPath = Join-Path $starterRoot "lib/manifest.ps1"
if (-not (Test-Path -LiteralPath $manifestLibraryPath)) { throw "Starter manifest is incomplete. Re-extract the bundle and try again." }
. $manifestLibraryPath
if (-not $SkipBanner) {
    if (-not (Test-Path -LiteralPath $bannerPath)) { throw "Full Speckit banner file is missing. Re-extract the bundle and try again." }
    . $bannerPath
    $bundleVersion = (Get-Content (Join-Path $starterRoot "VERSION") -Raw).Trim()
    Show-StarterBanner -EntryPoint ".\install.ps1" -Version $bundleVersion
}

function Write-Step([string]$Message) {
    Write-Host ("[Full Speckit] {0}" -f $Message) -ForegroundColor Cyan
}

function Invoke-Native([string]$Command, [string[]]$Arguments, [switch]$AllowFailure, [switch]$Quiet) {
    if ($DryRun) {
        Write-Host ("  DRY-RUN: {0} {1}" -f $Command, ($Arguments -join " "))
        return $true
    }
    # Windows PowerShell 5.1 wraps native stderr (including harmless Git
    # progress messages) as NativeCommandError. Temporarily relax preference
    # handling and decide success solely from the native process exit code.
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
    $succeeded = ($nativeExitCode -eq 0)
    if (-not $Quiet -or -not $succeeded) {
        foreach ($nativeLine in @($nativeOutput)) {
            if ($nativeLine -is [Management.Automation.ErrorRecord]) {
                Write-Host $nativeLine.Exception.Message
            }
            else {
                Write-Host $nativeLine
            }
        }
    }
    if (-not $succeeded -and -not $AllowFailure) {
        throw "Command failed: $Command $($Arguments -join ' ')"
    }
    return $succeeded
}

function Repair-ExtensionCompatibility([string]$ExtensionId, [string]$SourcePath) {
    $legacyPrefix = switch ($ExtensionId) {
        "pr-bridge" { "speckit.pr." }
        "ci-guard" { "speckit.ci." }
        default { return }
    }
    $newPrefix = "speckit.$ExtensionId."
    $manifestPath = Join-Path $SourcePath "extension.yml"
    $manifestLines = [IO.File]::ReadAllLines($manifestPath)
    for ($index = 0; $index -lt $manifestLines.Length; $index++) {
        $trimmed = $manifestLines[$index].TrimStart()
        if ($trimmed.StartsWith("- name:") -or $trimmed.StartsWith("command:")) {
            $manifestLines[$index] = $manifestLines[$index].Replace($legacyPrefix, $newPrefix)
        }
    }
    [IO.File]::WriteAllLines($manifestPath, $manifestLines, [Text.UTF8Encoding]::new($false))
}

function Test-ExtensionCommandFiles([string]$ManifestPath) {
    $extensionRoot = Split-Path $ManifestPath -Parent
    foreach ($line in [IO.File]::ReadAllLines($ManifestPath)) {
        $trimmed = $line.Trim()
        if (-not $trimmed.StartsWith("file:")) { continue }
        $relativePath = $trimmed.Substring(5).Trim().Trim('"').Trim("'")
        if ($relativePath -and -not (Test-Path -LiteralPath (Join-Path $extensionRoot $relativePath))) {
            return $false
        }
    }
    return $true
}

function Read-JsonFile([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    try { return Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json }
    catch { throw "Cannot read Spec Kit state file: $Path" }
}

function Install-ProfileBundle([string]$ProjectRoot) {
    <#
    Installs bundles/<profile>: presets and workflows that ship in this starter, the
    profile's workflow overlays, then 'specify bundle install --offline', which records
    the bundle and adds the workflows packaged inside the CLI (bugfix, assess).
    Must run with the project as the current directory.
    #>
    $bundleDir = Join-Path $starterRoot ("bundles/{0}" -f $Profile)
    $bundle = Read-BundleManifest (Join-Path $bundleDir "bundle.yml")
    if (-not $bundle) { throw "Profile bundle is missing: bundles/$Profile/bundle.yml" }
    Write-Step "Installing profile bundle '$($bundle.Id)' v$($bundle.Version)"

    # Presets: 'preset add' fails when the preset exists, so pick add, update or set-priority.
    $presetRegistry = Read-JsonFile (Join-Path $ProjectRoot ".specify/presets/.registry")
    foreach ($preset in $bundle.Presets) {
        $presetDir = Join-Path $starterRoot ("presets/{0}" -f $preset.Id)
        if (-not (Test-Path -LiteralPath (Join-Path $presetDir "preset.yml"))) {
            throw "Preset '$($preset.Id)' required by bundle '$($bundle.Id)' is missing from presets/."
        }
        $priority = if ($preset.Priority) { [string]$preset.Priority } else { "10" }
        $installed = $null
        if ($presetRegistry -and $presetRegistry.presets) { $installed = $presetRegistry.presets.PSObject.Properties[$preset.Id] }
        if (-not $installed) {
            Write-Step "Installing preset $($preset.Id) v$($preset.Version) (priority $priority)"
            Invoke-Native "specify" @("preset", "add", "--dev", $presetDir, "--priority", $priority) -Quiet | Out-Null
        }
        elseif ($ReinstallExtensions -or $installed.Value.version -ne $preset.Version) {
            Write-Step "Updating preset $($preset.Id) $($installed.Value.version) -> $($preset.Version) (priority $priority)"
            Invoke-Native "specify" @("preset", "update", $preset.Id, "--dev", $presetDir, "--priority", $priority) -Quiet | Out-Null
        }
        elseif ([string]$installed.Value.priority -ne $priority) {
            Write-Step "Setting preset $($preset.Id) priority $($installed.Value.priority) -> $priority"
            Invoke-Native "specify" @("preset", "set-priority", $preset.Id, $priority) -Quiet | Out-Null
        }
        else {
            Write-Step "Skipping preset $($preset.Id) v$($preset.Version) (already installed)"
        }
    }

    # Workflows owned by this starter; 'workflow add' overwrites, so it is safe to repeat.
    foreach ($workflow in $bundle.Workflows) {
        $workflowDir = Join-Path $starterRoot ("workflows/{0}" -f $workflow.Id)
        if (-not (Test-Path -LiteralPath (Join-Path $workflowDir "workflow.yml"))) { continue }  # packaged in the CLI
        Write-Step "Installing workflow $($workflow.Id) v$($workflow.Version)"
        Invoke-Native "specify" @("workflow", "add", "--dev", $workflowDir) -Quiet | Out-Null
    }

    # Profile overlays insert the profile's extension commands before the workflow slots.
    $overlayDir = Join-Path $bundleDir "overlays"
    if (Test-Path -LiteralPath $overlayDir) {
        foreach ($overlay in Get-ChildItem -LiteralPath $overlayDir -Filter "*.yml" -File | Sort-Object Name) {
            $overlayText = Get-Content -LiteralPath $overlay.FullName -Raw
            $overlayPriority = if ($overlayText -match '(?m)^priority:\s*(\d+)') { $Matches[1] } else { "10" }
            Write-Step "Adding workflow overlay $($overlay.BaseName) for profile '$Profile' (priority $overlayPriority)"
            Invoke-Native "specify" @("workflow", "overlay", "add", $overlay.FullName, "--priority", $overlayPriority) -Quiet | Out-Null
        }
    }

    # Online-only extensions are skipped by offline installs and 'bundle install --offline' would
    # refuse the bundle, so install a temporary copy without them (lib/profile_bundle.py does the same).
    $installDir = $bundleDir
    $listedIds = @($bundle.Extensions | ForEach-Object { $_.Id })
    $skippedIds = @($lock.extensions | Where-Object {
            (Test-LockOnlineOnly $_) -and ($listedIds -contains $_.id) -and
            -not (Test-Path -LiteralPath (Join-Path $ProjectRoot (".specify/extensions/{0}/extension.yml" -f $_.id)))
        } | ForEach-Object { $_.id } | Sort-Object)
    if ($skippedIds.Count -gt 0) {
        $installDir = Join-Path ([IO.Path]::GetTempPath()) ("full-speckit-bundle-{0}" -f [guid]::NewGuid().ToString("N"))
        Copy-Item -LiteralPath $bundleDir -Destination $installDir -Recurse -Force
        $manifestCopy = Join-Path $installDir "bundle.yml"
        $manifestText = [IO.File]::ReadAllText($manifestCopy)
        foreach ($skippedId in $skippedIds) {
            $pattern = "(?m)^[ \t]*-[ \t]*id:[ \t]*[`"']?" + [regex]::Escape($skippedId) + "[`"']?[ \t]*\r?\n(?:[ \t]+(?:version|priority|strategy):.*\r?\n)*"
            $manifestText = [regex]::Replace($manifestText, $pattern, "")
        }
        [IO.File]::WriteAllText($manifestCopy, $manifestText, (New-Object Text.UTF8Encoding $false))
        Write-Step "Online-only extensions not installed, left out of the bundle record: $($skippedIds -join ', ')"
    }

    # Records the bundle and installs CLI-packaged workflows; every other component is present by now.
    $bundleArgs = @("bundle", "install", $installDir, "--offline")
    $records = Read-JsonFile (Join-Path $ProjectRoot ".specify/bundle-records.json")
    $recorded = if ($records) { @($records.bundles) | Where-Object { $_.bundle_id -eq $bundle.Id } | Select-Object -First 1 } else { $null }
    if ($ReinstallExtensions -or ($recorded -and $recorded.version -ne $bundle.Version)) { $bundleArgs += "--refresh" }
    try { Invoke-Native "specify" $bundleArgs -Quiet | Out-Null }
    finally { if ($installDir -ne $bundleDir) { Remove-Item -LiteralPath $installDir -Recurse -Force -ErrorAction SilentlyContinue } }
}

function Resolve-Target([string]$PathValue) {
    if ([System.IO.Path]::IsPathRooted($PathValue)) {
        return [System.IO.Path]::GetFullPath($PathValue)
    }
    return [System.IO.Path]::GetFullPath((Join-Path (Get-Location) $PathValue))
}

function Get-PlainTextFromSecureString([Security.SecureString]$SecureValue) {
    $pointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($SecureValue)
    try { return [Runtime.InteropServices.Marshal]::PtrToStringBSTR($pointer) }
    finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($pointer) }
}

if (-not (Test-Path $lockPath) -or -not (Test-Path $profilePath) -or -not (Test-Path (Join-Path $PSScriptRoot "prerequisites.lock.json"))) {
    throw "Starter manifest is incomplete. Re-extract the bundle and try again."
}

$minimumCliVersion = [version](Get-Content (Join-Path $PSScriptRoot "prerequisites.lock.json") -Raw -Encoding UTF8 | ConvertFrom-Json).specifyCli.minimumVersion

if (-not (Get-Command specify -ErrorAction SilentlyContinue)) {
    throw "The 'specify' CLI is required. Install Spec Kit CLI $minimumCliVersion or newer first."
}
if (-not $Offline -and -not (Get-Command git -ErrorAction SilentlyContinue)) {
    throw "Git is required for the resilient download fallback."
}

$versionOutput = (& specify --version 2>$null | Out-String).Trim()
if ($versionOutput -notmatch '(\d+\.\d+\.\d+)') {
    throw "Cannot determine Spec Kit CLI version from: $versionOutput"
}
$installedCliVersion = [version]$Matches[1]
if ($installedCliVersion -lt $minimumCliVersion) {
    throw "Spec Kit CLI $minimumCliVersion+ is required; found $installedCliVersion."
}

$target = Resolve-Target $TargetPath
if (-not (Test-Path $target)) {
    Write-Step "Creating target directory: $target"
    if (-not $DryRun) { New-Item -ItemType Directory -Path $target -Force | Out-Null }
}

$specifyDir = Join-Path $target ".specify"
if (-not $SkipInit -and -not (Test-Path $specifyDir)) {
    $hasContent = (Test-Path $target) -and (@(Get-ChildItem -LiteralPath $target -Force -ErrorAction SilentlyContinue).Count -gt 0)
    if ($hasContent -and -not $Force) {
        throw "Target is not empty. Re-run with -Force to initialize Spec Kit into an existing customer project."
    }
    Write-Step "Initializing Spec Kit in $target"
    $initArgs = @("init", "--here", "--integration", $Integration, "--script", "ps", "--ignore-agent-tools")
    if ($Integration -in @("copilot", "codex")) { $initArgs += @("--integration-options=--skills") }
    # The installer already blocks non-empty targets unless -Force was explicitly supplied.
    # Passing --force here makes Spec Kit init non-interactive for automation.
    $initArgs += "--force"
    if ($DryRun -and -not (Test-Path $target)) {
        Invoke-Native "specify" $initArgs -Quiet | Out-Null
    }
    else {
        Push-Location $target
        try { Invoke-Native "specify" $initArgs -Quiet | Out-Null }
        finally { Pop-Location }
    }
}
elseif (-not (Test-Path $specifyDir) -and -not $DryRun) {
    throw "No .specify directory found at $target. Remove -SkipInit or initialize Spec Kit first."
}

# Spec Kit works on feature branches, and editor hooks that look for the project root (.git)
# can hang without one. Runs after 'specify init', whose empty-target guard .git would trip.
if (Get-Command git -ErrorAction SilentlyContinue) {
    $insideRepository = $false
    if (Test-Path $target) {
        # git prints "fatal: not a git repository" on stderr; under 'Stop' PowerShell 5.1 would throw on it.
        $previousPreference = $ErrorActionPreference
        $ErrorActionPreference = "Continue"
        try {
            & git -C $target rev-parse --is-inside-work-tree *> $null
            $insideRepository = ($LASTEXITCODE -eq 0)
        }
        finally { $ErrorActionPreference = $previousPreference }
    }
    if (-not $insideRepository) {
        Write-Step "Initializing a git repository in $target"
        Invoke-Native "git" @("-C", $target, "init", "--quiet") | Out-Null
    }
}
else {
    Write-Warning "git is not installed; $target is not a git repository. Install Git, then run 'git init' there."
}

$integrationStatePath = Join-Path $target ".specify/integration.json"
if (Test-Path -LiteralPath $integrationStatePath) {
    try { $integrationState = Get-Content $integrationStatePath -Raw | ConvertFrom-Json }
    catch { throw "Cannot read integration state: $integrationStatePath" }
    $currentIntegration = $integrationState.default_integration
    if ($currentIntegration -and $currentIntegration -ne $Integration) {
        if (-not $SwitchIntegration) {
            throw "Target uses integration '$currentIntegration', but '$Integration' was requested. Re-run with -SwitchIntegration to change it explicitly."
        }
        Write-Step "Switching Spec Kit integration from '$currentIntegration' to '$Integration'"
        $switchArgs = @("integration", "switch", $Integration, "--script", "ps", "--force")
        if ($Integration -in @("copilot", "codex")) { $switchArgs += "--integration-options=--skills" }
        Push-Location $target
        try { Invoke-Native "specify" $switchArgs | Out-Null }
        finally { Pop-Location }
    }
}
$lock = Get-Content $lockPath -Raw | ConvertFrom-Json
$extensionIds = Get-Content $profilePath |
    ForEach-Object { $_.Trim() } |
    Where-Object { $_ -and -not $_.StartsWith("#") }

Write-Step "Installing profile '$Profile' with $($extensionIds.Count) extensions"
$locationPushed = $false
if (Test-Path $target) {
    Push-Location $target
    $locationPushed = $true
}
elseif (-not $DryRun) {
    throw "Target directory does not exist: $target"
}
try {
    foreach ($id in $extensionIds) {
        $extension = $lock.extensions | Where-Object { $_.id -eq $id } | Select-Object -First 1
        if (-not $extension) { throw "Extension '$id' is missing from extensions.lock.json." }

        $installedExtensionRoot = Join-Path $target (".specify/extensions/{0}" -f $id)
        $installedGitMetadata = Join-Path $installedExtensionRoot ".git"
        if ((Test-Path -LiteralPath $installedGitMetadata) -and -not $DryRun) {
            # --dev installs must not retain nested repository metadata. This
            # cleanup is scoped to the installed extension, never project .git.
            Get-ChildItem -LiteralPath $installedGitMetadata -Recurse -Force -ErrorAction SilentlyContinue |
                ForEach-Object { if (-not $_.PSIsContainer) { $_.IsReadOnly = $false } }
            Remove-Item -LiteralPath $installedGitMetadata -Recurse -Force -ErrorAction Stop
        }

        $installedManifest = Join-Path $target (".specify/extensions/{0}/extension.yml" -f $id)
        if ((Test-Path $installedManifest) -and -not $ReinstallExtensions) {
            # Exact comparison with the extension's own version (an unanchored match took 1.0.1 for 1.0.10).
            $installedInfo = Read-ExtensionManifest $installedManifest
            if ($installedInfo -and $installedInfo.Version -eq $extension.version) {
                if (Test-ExtensionCommandFiles $installedManifest) {
                    Write-Step "Skipping $id v$($extension.version) (already installed)"
                    continue
                }
                Write-Warning "Reinstalling $id because its manifest references missing command files."
            }
        }

        if (Test-LockBundled $extension) {
            # Shipped inside the Spec Kit CLI: resolved locally, no network needed.
            Write-Step "Installing $id v$($extension.version) bundled with the Spec Kit CLI"
            Invoke-Native "specify" @("extension", "add", $id, "--force") -Quiet | Out-Null
            continue
        }
        if ($Offline -and (Test-LockOnlineOnly $extension)) {
            Write-Warning "Offline mode: skipping $id (online-only, not redistributed in this bundle). Rerun without -Offline to install it from $($extension.repository)."
            continue
        }

        $vendorSource = $null
        $isMirror = $false
        if ($extension.PSObject.Properties["source"] -and $extension.source) {
            $vendorSource = Join-Path $starterRoot $extension.source
            $vendorManifest = Read-ExtensionManifest (Join-Path $vendorSource "extension.yml")
            if (-not $vendorManifest) {
                throw "Vendored source for '$id' is missing: $vendorSource"
            }
            if ($vendorManifest.Version -ne $extension.version) {
                throw "Vendored source for '$id' declares version $($vendorManifest.Version), but extensions.lock.json pins $($extension.version)."
            }
            Write-Step "Installing $id v$($extension.version) from vendored source $($extension.source)"
        }
        elseif ($extension.PSObject.Properties["mirror"] -and $extension.mirror) {
            $mirrorManifest = Read-ExtensionManifest (Join-Path (Join-Path $starterRoot $extension.mirror) "extension.yml")
            if ($mirrorManifest -and $mirrorManifest.Version -eq $extension.version) {
                # Pristine offline snapshot of the pinned tag; compatibility repair still applies below.
                $vendorSource = Join-Path $starterRoot $extension.mirror
                $isMirror = $true
                Write-Step "Installing $id v$($extension.version) from offline mirror $($extension.mirror)"
            }
            elseif ($mirrorManifest) {
                $staleMirror = "Offline mirror $($extension.mirror) holds $id v$($mirrorManifest.Version), but extensions.lock.json pins v$($extension.version)."
                if ($Offline) { throw "$staleMirror Refresh it with build-offline-bundle.ps1 -RefreshMirrors." }
                Write-Warning "$staleMirror Installing from the pinned Git tag instead."
            }
        }
        if (-not $vendorSource) {
            if ($Offline) { throw "Offline mode: no vendored source or matching mirror for '$id'. Restore vendor/mirror or install online." }
            Write-Step "Installing $id v$($extension.version) from pinned Git tag $($extension.ref)"
        }
        $clonePath = Join-Path ([System.IO.Path]::GetTempPath()) ("full-speckit-{0}-{1}" -f $id, [guid]::NewGuid().ToString("N"))
        try {
            if ($vendorSource) {
                # The vendored/mirrored folder must match contentSha256 in the lock.
                Assert-LockContent $extension $vendorSource
                if ($DryRun) { Write-Host ("  DRY-RUN: copy {0} {1}" -f $vendorSource, $clonePath) }
                else { Copy-Item -LiteralPath $vendorSource -Destination $clonePath -Recurse -Force }
            }
            else {
                Invoke-Native "git" @("-c", "advice.detachedHead=false", "clone", "--depth", "1", "--branch", $extension.ref, $extension.repository, $clonePath) | Out-Null
                # Tags can be moved upstream: the clone must be the commit pinned in extensions.lock.json.
                if (-not $DryRun -and $extension.PSObject.Properties["commit"] -and $extension.commit) {
                    $clonedCommit = (& git -C $clonePath rev-parse HEAD | Out-String).Trim()
                    if ($clonedCommit -ne $extension.commit) {
                        throw "Tag $($extension.ref) of $($extension.repository) now points to $clonedCommit, but extensions.lock.json pins $($extension.commit). Not installing $id."
                    }
                }
            }
            if (-not $DryRun) {
                if (-not $vendorSource -or $isMirror) { Repair-ExtensionCompatibility $id $clonePath }
                $sourceGitMetadata = Join-Path $clonePath ".git"
                if (Test-Path -LiteralPath $sourceGitMetadata) {
                    Get-ChildItem -LiteralPath $sourceGitMetadata -Recurse -Force -ErrorAction SilentlyContinue |
                        ForEach-Object { if (-not $_.PSIsContainer) { $_.IsReadOnly = $false } }
                    Remove-Item -LiteralPath $sourceGitMetadata -Recurse -Force -ErrorAction Stop
                }
            }
            Invoke-Native "specify" @("extension", "add", $clonePath, "--dev", "--force") -Quiet | Out-Null
        }
        finally {
            if ((Test-Path $clonePath) -and $clonePath.StartsWith([System.IO.Path]::GetTempPath(), [StringComparison]::OrdinalIgnoreCase)) {
                Remove-Item -LiteralPath $clonePath -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }

    # Windows PowerShell 5.1 reads BOM-less .ps1 files as ANSI, so extension
    # scripts containing non-ASCII text (emoji, accents) fail to parse. Add a
    # UTF-8 BOM to those installed copies only.
    $extensionsRoot = Join-Path $target ".specify/extensions"
    if ((Test-Path -LiteralPath $extensionsRoot) -and -not $DryRun) {
        foreach ($script in Get-ChildItem -LiteralPath $extensionsRoot -Recurse -Filter "*.ps1" -File) {
            $bytes = [IO.File]::ReadAllBytes($script.FullName)
            $hasBom = $bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF
            if (-not $hasBom -and ($bytes | Where-Object { $_ -gt 127 } | Select-Object -First 1)) {
                [IO.File]::WriteAllBytes($script.FullName, [byte[]](@(0xEF, 0xBB, 0xBF) + $bytes))
            }
        }
    }

    # Roadmap v0.1.0 may carry its own nested sample .specify directory.
    $nestedRoadmapState = Join-Path $target ".specify/extensions/roadmap/.specify"
    if ((Test-Path $nestedRoadmapState) -and -not $DryRun) {
        Remove-Item -LiteralPath $nestedRoadmapState -Recurse -Force
    }

    $roadmapExtension = Join-Path $target ".specify/extensions/roadmap"
    if (Test-Path $roadmapExtension) {
        $roadmapConfig = Join-Path $roadmapExtension "roadmap-config.yml"
        if ((-not (Test-Path $roadmapConfig) -or $Force) -and -not $DryRun) {
            Copy-Item (Join-Path $starterRoot "configs/roadmap-config.yml") $roadmapConfig -Force
        }
    }

    $jiraExtension = Join-Path $target ".specify/extensions/jira"
    if ((Test-Path $jiraExtension) -and $JiraProjectKey -and -not $DryRun) {
        $jiraTemplate = Get-Content (Join-Path $starterRoot "configs/jira-config.template.yml") -Raw
        $jiraContent = $jiraTemplate.Replace("{{MCP_SERVER_NAME}}", $McpServerName).Replace("{{JIRA_PROJECT_KEY}}", $JiraProjectKey)
        Set-Content -LiteralPath (Join-Path $jiraExtension "jira-config.yml") -Value $jiraContent -Encoding utf8
    }

    # After extensions: overlays dispatch extension commands and the bundle requires them.
    if (-not $SkipWorkflows) { Install-ProfileBundle $target }
}
finally {
    if ($locationPushed) { Pop-Location }
}

if ($ConfigureJira) {
    if (-not $JiraUrl -or -not $JiraProjectKey) {
        throw "-ConfigureJira requires -JiraUrl and -JiraProjectKey."
    }
    if (-not (Get-Command uvx -ErrorAction SilentlyContinue)) {
        throw "uvx is required to run mcp-atlassian. Install uv first."
    }
    if ($Integration -eq "claude" -and -not (Get-Command claude -ErrorAction SilentlyContinue)) {
        throw "Claude Code CLI is required for automatic Jira MCP registration with the claude integration."
    }
    if ($Integration -eq "codex" -and -not (Get-Command codex -ErrorAction SilentlyContinue)) {
        throw "Codex CLI is required for automatic Jira MCP registration with the codex integration."
    }

    $tokenValue = $env:JIRA_PERSONAL_TOKEN
    if (-not $DryRun -and -not $tokenValue) {
        $secureToken = Read-Host "Jira Personal Access Token" -AsSecureString
        $tokenValue = Get-PlainTextFromSecureString $secureToken
    }
    if ($tokenValue -match "[`r`n]") { throw "Jira token must be a single line." }

    $secretDir = Join-Path ([Environment]::GetFolderPath("UserProfile")) ".full-speckit/secrets"
    $secretFileName = "jira-{0}.env" -f $JiraProjectKey.ToLowerInvariant()
    $secretFile = Join-Path $secretDir $secretFileName
    if (-not $DryRun) {
        New-Item -ItemType Directory -Path $secretDir -Force | Out-Null
        [IO.File]::WriteAllLines(
            $secretFile,
            @("JIRA_URL=$JiraUrl", "JIRA_PERSONAL_TOKEN=$tokenValue", "JIRA_SSL_VERIFY=true"),
            [Text.UTF8Encoding]::new($false)
        )
        # Only the current user may read the token file.
        try {
            if ($env:OS -eq "Windows_NT") {
                $acl = New-Object Security.AccessControl.FileSecurity
                $acl.SetAccessRuleProtection($true, $false)
                $owner = [Security.Principal.WindowsIdentity]::GetCurrent().Name
                $acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule($owner, "FullControl", "Allow")))
                Set-Acl -LiteralPath $secretFile -AclObject $acl
            }
            else { & chmod 600 $secretFile }
        }
        catch { Write-Warning "Could not restrict access to $secretFile to the current user: $($_.Exception.Message)" }
    }
    $tokenValue = $null

    switch ($Integration) {
        "claude" {
            $alreadyRegistered = $false
            if (-not $DryRun) {
                Push-Location $target
                try {
                    & claude mcp get $McpServerName *> $null
                    $alreadyRegistered = ($LASTEXITCODE -eq 0)
                }
                finally { Pop-Location }
            }
            if ($alreadyRegistered -and -not $ReplaceMcpServer) {
                Write-Warning "Claude MCP server '$McpServerName' already exists; its registration was left unchanged."
            }
            else {
                Push-Location $target
                try {
                    if ($alreadyRegistered) {
                        Invoke-Native "claude" @("mcp", "remove", "--scope", "local", $McpServerName) | Out-Null
                    }
                    Write-Step "Registering Jira MCP server '$McpServerName' for Claude Code"
                    Invoke-Native "claude" @(
                        "mcp", "add", "--transport", "stdio", "--scope", "local", $McpServerName, "--",
                        "uvx", "--system-certs", "--env-file", $secretFile,
                        "--from", "mcp-atlassian==$McpAtlassianVersion", "mcp-atlassian"
                    ) | Out-Null
                }
                finally { Pop-Location }
            }
        }
        "copilot" {
            $vscodeDir = Join-Path $target ".vscode"
            $mcpConfigPath = Join-Path $vscodeDir "mcp.json"
            if (Test-Path -LiteralPath $mcpConfigPath) {
                try { $mcpConfig = Get-Content $mcpConfigPath -Raw | ConvertFrom-Json }
                catch { throw "Cannot update invalid VS Code MCP config: $mcpConfigPath" }
            }
            else {
                $mcpConfig = [pscustomobject]@{ servers = [pscustomobject]@{} }
            }
            if (-not $mcpConfig.PSObject.Properties["servers"]) {
                $mcpConfig | Add-Member -NotePropertyName servers -NotePropertyValue ([pscustomobject]@{})
            }
            $existingServer = $mcpConfig.servers.PSObject.Properties[$McpServerName]
            if ($existingServer -and -not $ReplaceMcpServer) {
                Write-Warning "VS Code MCP server '$McpServerName' already exists; its registration was left unchanged."
            }
            else {
                $portableSecretPath = '${userHome}/.full-speckit/secrets/' + $secretFileName
                $serverDefinition = [pscustomobject][ordered]@{
                    type = "stdio"
                    command = "uvx"
                    args = @(
                        "--system-certs", "--from", "mcp-atlassian==$McpAtlassianVersion", "mcp-atlassian"
                    )
                    envFile = $portableSecretPath
                }
                if ($existingServer) { $existingServer.Value = $serverDefinition }
                else { $mcpConfig.servers | Add-Member -NotePropertyName $McpServerName -NotePropertyValue $serverDefinition }
                Write-Step "Writing Jira MCP server '$McpServerName' for GitHub Copilot/VS Code"
                if (-not $DryRun) {
                    New-Item -ItemType Directory -Path $vscodeDir -Force | Out-Null
                    [IO.File]::WriteAllText(
                        $mcpConfigPath,
                        (($mcpConfig | ConvertTo-Json -Depth 20) + [Environment]::NewLine),
                        [Text.UTF8Encoding]::new($false)
                    )
                }
            }
        }
        "codex" {
            $alreadyRegistered = $false
            if (-not $DryRun) {
                & codex mcp get $McpServerName *> $null
                $alreadyRegistered = ($LASTEXITCODE -eq 0)
            }
            if ($alreadyRegistered -and -not $ReplaceMcpServer) {
                Write-Warning "Codex MCP server '$McpServerName' already exists; its registration was left unchanged."
            }
            else {
                if ($alreadyRegistered) {
                    Invoke-Native "codex" @("mcp", "remove", $McpServerName) | Out-Null
                }
                Write-Step "Registering Jira MCP server '$McpServerName' for Codex"
                Invoke-Native "codex" @(
                    "mcp", "add", $McpServerName, "--", "uvx", "--system-certs", "--env-file", $secretFile,
                    "--from", "mcp-atlassian==$McpAtlassianVersion", "mcp-atlassian"
                ) | Out-Null
            }
        }
    }
}

# Agents are rendered after MCP registration so Copilot tool allowlists include it.
if (-not $SkipAgents) {
    $agentInstallArguments = @{ TargetPath = $target; Profile = $Profile; Integration = $Integration }
    if ($DryRun) { $agentInstallArguments.DryRun = $true }
    & (Join-Path $starterRoot "agents/install-agents.ps1") @agentInstallArguments
}
# Lifecycle tools (trace, ops, env_check), project memory and the install stamp read by tools/fleet.py.
Write-Step "Installing lifecycle tools"
if (-not $DryRun) {
    $toolsTarget = Join-Path $target ".specify/full-speckit"
    New-Item -ItemType Directory -Path $toolsTarget -Force | Out-Null
    foreach ($tool in @("trace.py", "ops.py", "env_check.py")) {
        Copy-Item -LiteralPath (Join-Path $starterRoot "tools/$tool") -Destination (Join-Path $toolsTarget $tool) -Force
    }
    $memoryPath = Join-Path $target ".specify/memory/project-memory.md"
    if (-not (Test-Path -LiteralPath $memoryPath)) {
        New-Item -ItemType Directory -Path (Split-Path $memoryPath -Parent) -Force | Out-Null
        Copy-Item -LiteralPath (Join-Path $starterRoot "tools/templates/project-memory.md") -Destination $memoryPath
    }
    $stamp = [ordered]@{
        bundle        = "full-speckit"
        version       = (Get-Content (Join-Path $starterRoot "VERSION") -Raw).Trim()
        profile       = $Profile
        integration   = $Integration
        skipAgents    = [bool]$SkipAgents
        skipWorkflows = [bool]$SkipWorkflows
        installedAt   = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
    }
    $stampJson = $stamp | ConvertTo-Json
    [IO.File]::WriteAllText((Join-Path $toolsTarget "install.json"), $stampJson + "`n", (New-Object Text.UTF8Encoding($false)))
}
Write-Step "Validating installation"
if (-not $DryRun) {
    & (Join-Path $starterRoot "checks/validate-install.ps1") -TargetPath $target -Profile $Profile -Integration $Integration -SkipAgents:$SkipAgents -SkipWorkflows:$SkipWorkflows
    if ($LASTEXITCODE -ne 0) { throw "Post-install validation failed." }
}

Write-Host ""
Write-Host "Full Speckit Starter - Multi Agent installed successfully." -ForegroundColor Green
Write-Host "Target : $target"
Write-Host "Profile: $Profile"
if (-not $SkipAgents) {
    Write-Host "Agents : see docs/AGENTS.md in the starter bundle."
}
if (-not $SkipWorkflows) {
    if ($SkipAgents) {
        Write-Host "Workflow: specify workflow run full-speckit-delivery -i spec=""<feature>"" (see docs/WORKFLOW.md)"
    }
    else {
        Write-Host "Workflow: commit .specify and the agent folders, then: py -3 .specify\harness\run_workflow.py run ""<feature>"" (see docs/WORKFLOW.md)"
    }
}
Write-Host "Next   : Review docs/USAGE.md in the starter bundle."
if ($installLog) {
    Stop-Transcript | Out-Null
    $logDirectory = Join-Path $target ".specify/full-speckit"
    New-Item -ItemType Directory -Path $logDirectory -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $logDirectory ".gitignore"), "install.log`n")
    Move-Item -LiteralPath $installLog -Destination (Join-Path $logDirectory "install.log") -Force
}


