[CmdletBinding()]
param(
    [string]$TargetPath = ".",
    [ValidateSet("lean-delivery", "new-project", "brownfield-maintenance", "jira-support", "full-governed")]
    [string]$Profile = "full-governed",
    [ValidateSet("claude", "copilot", "codex")]
    [string]$Integration = "codex",
    [switch]$SkipAgents,
    [switch]$SkipWorkflows
)

$ErrorActionPreference = "Stop"
$starterRoot = Split-Path $PSScriptRoot -Parent
$target = if ([IO.Path]::IsPathRooted($TargetPath)) { [IO.Path]::GetFullPath($TargetPath) } else { [IO.Path]::GetFullPath((Join-Path (Get-Location) $TargetPath)) }
$failures = @()

if (-not (Get-Command specify -ErrorAction SilentlyContinue)) { $failures += "specify command is unavailable" }
if (-not (Test-Path (Join-Path $target ".specify"))) { $failures += ".specify directory is missing" }
if (Get-Command git -ErrorAction SilentlyContinue) {
    # git prints "fatal: not a git repository" on stderr; under 'Stop' PowerShell 5.1 would throw on it.
    $ErrorActionPreference = "Continue"
    try { & git -C $target rev-parse --is-inside-work-tree *> $null; $insideRepository = ($LASTEXITCODE -eq 0) }
    finally { $ErrorActionPreference = "Stop" }
    if (-not $insideRepository) { $failures += "project is not a git repository (run 'git init' in $target)" }
}
else { $failures += "git is not installed (Spec Kit needs a git repository)" }

$profilePath = Join-Path $starterRoot ("profiles/{0}.txt" -f $Profile)
$ids = Get-Content $profilePath | ForEach-Object { $_.Trim() } | Where-Object { $_ -and -not $_.StartsWith("#") }
$lock = Get-Content (Join-Path $starterRoot "extensions.lock.json") -Raw | ConvertFrom-Json
# Online-only extensions are skipped by offline installs: report them, do not fail.
$skippedOnlineOnly = @()
foreach ($id in $ids) {
    $manifest = Join-Path $target (".specify/extensions/{0}/extension.yml" -f $id)
    if (-not (Test-Path $manifest)) {
        $lockEntry = $lock.extensions | Where-Object { $_.id -eq $id } | Select-Object -First 1
        if ($lockEntry -and $lockEntry.PSObject.Properties["onlineOnly"] -and $lockEntry.onlineOnly) {
            $skippedOnlineOnly += $id
            Write-Warning "online-only extension not installed (expected after an offline install): $id"
        }
        else { $failures += "extension missing: $id" }
    }
}

$integrationStatePath = Join-Path $target ".specify/integration.json"
if (Test-Path -LiteralPath $integrationStatePath) {
    try {
        $integrationState = Get-Content $integrationStatePath -Raw | ConvertFrom-Json
        if ($integrationState.default_integration -ne $Integration) {
            $failures += "default integration mismatch: expected '$Integration', found '$($integrationState.default_integration)'"
        }
    }
    catch { $failures += "invalid integration state: $integrationStatePath" }
}
else { $failures += "integration state is missing" }

$skillsRelativePath = switch ($Integration) {
    "claude" { ".claude/skills" }
    "copilot" { ".github/skills" }
    "codex" { ".agents/skills" }
}
$skillsDir = Join-Path $target $skillsRelativePath
if (-not (Test-Path -LiteralPath $skillsDir)) {
    $failures += "skills directory is missing for '$Integration': $skillsRelativePath"
}else {
    $legacySkills = @(Get-ChildItem -LiteralPath $skillsDir -Directory -Force | Where-Object { $_.Name.StartsWith("full-speckit-") })
    if ($legacySkills.Count -gt 0) {
        $failures += "legacy full-speckit skills remain (remove them and reinstall): $($legacySkills.Name -join ', ')"
    }
    $requiredCoreSkill = Join-Path $skillsDir "speckit-specify/SKILL.md"
    if (-not (Test-Path -LiteralPath $requiredCoreSkill)) {
        $failures += "core skill is missing: speckit-specify"
    }
    # Agents call extension skills by exact name; every pinned skill must exist.
    foreach ($id in ($ids | Where-Object { $skippedOnlineOnly -notcontains $_ })) {
        $lockEntry = $lock.extensions | Where-Object { $_.id -eq $id } | Select-Object -First 1
        foreach ($skill in @($lockEntry.skills)) {
            if ($skill -and -not (Test-Path -LiteralPath (Join-Path $skillsDir "$skill/SKILL.md"))) {
                $failures += "skill missing for extension '$id': $skillsRelativePath/$skill"
            }
        }
    }
    foreach ($skillFile in Get-ChildItem -LiteralPath $skillsDir -Recurse -File -Filter "SKILL.md") {
        $skillText = Get-Content $skillFile.FullName -Raw
        if ($skillText -match '(?m)^name:\s*["'']?full-speckit-' -or $skillText -match '[/$]full-speckit-') {
            $failures += "legacy invocation remains in skill: $($skillFile.FullName)"
        }
    }
}

if (-not $SkipAgents) {
    $agentLayout = switch ($Integration) {
        "claude" { @{ Directory = ".claude/agents"; Suffix = ".md" } }
        "copilot" { @{ Directory = ".github/agents"; Suffix = ".agent.md" } }
        "codex" { @{ Directory = ".codex/agents"; Suffix = ".toml" } }
    }
    $agentListPath = Join-Path $starterRoot ("agents/profiles/{0}.txt" -f $Profile)
    $agentIds = @(Get-Content $agentListPath | ForEach-Object { $_.Trim() } | Where-Object { $_ -and -not $_.StartsWith("#") })
    foreach ($agentId in $agentIds) {
        $agentPath = Join-Path $target (Join-Path $agentLayout.Directory ($agentId + $agentLayout.Suffix))
        if (-not (Test-Path -LiteralPath $agentPath)) { $failures += "agent missing: $($agentLayout.Directory)/$agentId$($agentLayout.Suffix)" }
    }
    foreach ($harnessFile in @(".specify/harness/effective.json", ".specify/harness/hooks/harness_hook.py", ".specify/harness/hooks/run-hook.sh", ".specify/harness/run_workflow.py", ".specify/harness/workflow-claude-settings.json")) {
        if (-not (Test-Path -LiteralPath (Join-Path $target $harnessFile))) { $failures += "harness file missing: $harnessFile" }
    }
    $effectivePath = Join-Path $target ".specify/harness/effective.json"
    if ($Integration -eq "claude" -and (Test-Path -LiteralPath $effectivePath)) {
        # Session-wide read guards must reach .claude/settings.json.
        $sessionRules = @((Get-Content $effectivePath -Raw -Encoding UTF8 | ConvertFrom-Json).runtime.claudeSessionDeny | Where-Object { $_ })
        if ($sessionRules.Count -gt 0) {
            $settingsPath = Join-Path $target ".claude/settings.json"
            $denyRules = @()
            if (Test-Path -LiteralPath $settingsPath) {
                try { $denyRules = @((Get-Content $settingsPath -Raw -Encoding UTF8 | ConvertFrom-Json).permissions.deny) } catch { $denyRules = @() }
            }
            $missingRules = @($sessionRules | Where-Object { $_ -notin $denyRules })
            if ($missingRules.Count -gt 0) { $failures += "permissions.deny in .claude/settings.json is missing: $($missingRules -join ', ')" }
        }
    }
}

foreach ($lifecycleFile in @(".specify/full-speckit/trace.py", ".specify/full-speckit/ops.py", ".specify/full-speckit/env_check.py", ".specify/full-speckit/install.json", ".specify/memory/project-memory.md")) {
    if (-not (Test-Path -LiteralPath (Join-Path $target $lifecycleFile))) { $failures += "lifecycle file missing: $lifecycleFile" }
}
$stampPath = Join-Path $target ".specify/full-speckit/install.json"
if (Test-Path -LiteralPath $stampPath) {
    $installStamp = Get-Content $stampPath -Raw -Encoding UTF8 | ConvertFrom-Json
    $starterVersion = (Get-Content (Join-Path $starterRoot "VERSION") -Raw).Trim()
    if ($installStamp.version -ne $starterVersion -or $installStamp.profile -ne $Profile -or $installStamp.integration -ne $Integration) {
        $failures += "install stamp is $($installStamp.version)/$($installStamp.profile)/$($installStamp.integration), expected $starterVersion/$Profile/$Integration"
    }
}

if (-not $SkipWorkflows) {
    . (Join-Path $starterRoot "lib/manifest.ps1")
    $bundleDir = Join-Path $starterRoot ("bundles/{0}" -f $Profile)
    $bundle = Read-BundleManifest (Join-Path $bundleDir "bundle.yml")
    function Read-State([string]$RelativePath) {
        $path = Join-Path $target $RelativePath
        if (-not (Test-Path -LiteralPath $path)) { return $null }
        try { return Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json } catch { return $null }
    }
    if (-not $bundle) { $failures += "profile bundle is missing in the starter: bundles/$Profile/bundle.yml" }
    else {
        $presetRegistry = Read-State ".specify/presets/.registry"
        foreach ($preset in $bundle.Presets) {
            $entry = if ($presetRegistry -and $presetRegistry.presets) { $presetRegistry.presets.PSObject.Properties[$preset.Id] } else { $null }
            $priority = if ($preset.Priority) { [string]$preset.Priority } else { "10" }
            if (-not $entry) { $failures += "preset missing: $($preset.Id)" }
            elseif ($entry.Value.version -ne $preset.Version) { $failures += "preset $($preset.Id) is v$($entry.Value.version), bundle pins v$($preset.Version)" }
            elseif ([string]$entry.Value.priority -ne $priority) { $failures += "preset $($preset.Id) has priority $($entry.Value.priority), bundle requires $priority" }
            elseif ($entry.Value.enabled -eq $false) { $failures += "preset disabled: $($preset.Id)" }
        }
        $workflowRegistry = Read-State ".specify/workflows/workflow-registry.json"
        foreach ($workflow in $bundle.Workflows) {
            $entry = if ($workflowRegistry -and $workflowRegistry.workflows) { $workflowRegistry.workflows.PSObject.Properties[$workflow.Id] } else { $null }
            if (-not $entry -or -not (Test-Path -LiteralPath (Join-Path $target ".specify/workflows/$($workflow.Id)/workflow.yml"))) { $failures += "workflow missing: $($workflow.Id)" }
            elseif ($entry.Value.version -ne $workflow.Version) { $failures += "workflow $($workflow.Id) is v$($entry.Value.version), bundle pins v$($workflow.Version)" }
        }
        $overlayDir = Join-Path $bundleDir "overlays"
        if (Test-Path -LiteralPath $overlayDir) {
            foreach ($overlay in Get-ChildItem -LiteralPath $overlayDir -Filter "*.yml" -File) {
                $overlayText = Get-Content -LiteralPath $overlay.FullName -Raw
                $overlayId = if ($overlayText -match '(?m)^id:\s*["'']?([\w.-]+)') { $Matches[1] } else { $null }
                $extends = if ($overlayText -match '(?m)^extends:\s*["'']?([\w.-]+)') { $Matches[1] } else { $null }
                $installedOverlay = Join-Path $target ".specify/workflows/overlays/$extends/$overlayId.yml"
                if (-not $overlayId -or -not $extends -or -not (Test-Path -LiteralPath $installedOverlay)) {
                    $failures += "workflow overlay missing: .specify/workflows/overlays/$extends/$overlayId.yml"
                }
                elseif ((Get-Content -LiteralPath $installedOverlay -Raw) -notmatch '(?m)^enabled:\s*true') {
                    $failures += "workflow overlay disabled: $overlayId"
                }
            }
        }
        $records = Read-State ".specify/bundle-records.json"
        $record = if ($records) { @($records.bundles) | Where-Object { $_.bundle_id -eq $bundle.Id } | Select-Object -First 1 } else { $null }
        if (-not $record) { $failures += "bundle not recorded: $($bundle.Id)" }
        elseif ($record.version -ne $bundle.Version) { $failures += "bundle $($bundle.Id) recorded as v$($record.version), starter ships v$($bundle.Version)" }
    }
}

if ($failures.Count -gt 0) {
    Write-Host "Validation failed:" -ForegroundColor Red
    $failures | ForEach-Object { Write-Host "  - $_" }
    exit 1
}

Push-Location $target
try {
    $listOutput = & specify extension list 2>&1 | Out-String
    if ($LASTEXITCODE -ne 0) { throw "specify extension list failed" }
    $integrationOutput = & specify integration status --json 2>&1 | Out-String
    if ($LASTEXITCODE -ne 0) { throw "specify integration status failed: $integrationOutput" }
}
finally { Pop-Location }

# Environment warnings (PyYAML for Spec Kit templates, slow Write/Edit hooks of Claude Code plugins).
# They do not fail validation: the bundle is installed, the machine needs attention.
$envCheck = Join-Path $target ".specify/full-speckit/env_check.py"
$python = @(@{ Command = "py"; Prefix = @("-3") }, @{ Command = "python3"; Prefix = @() }, @{ Command = "python"; Prefix = @() }) |
    Where-Object { Get-Command $_.Command -ErrorAction SilentlyContinue } | Select-Object -First 1
if ($python -and (Test-Path -LiteralPath $envCheck)) {
    $envArguments = $python.Prefix + @($envCheck, "--project", $target)
    try { $envOutput = @(& $python.Command @envArguments 2>$null) } catch { $envOutput = @() }
    foreach ($line in $envOutput | Where-Object { $_ -like "WARN*" }) { Write-Host $line -ForegroundColor Yellow }
}

if ($skippedOnlineOnly.Count -gt 0) {
    Write-Host ("Full Speckit validation passed: {0} of {1} extensions required by '{2}' are present ({3} online-only skipped)." -f ($ids.Count - $skippedOnlineOnly.Count), $ids.Count, $Profile, $skippedOnlineOnly.Count) -ForegroundColor Green
}
else {
    Write-Host ("Full Speckit validation passed: {0} extensions required by '{1}' are present." -f $ids.Count, $Profile) -ForegroundColor Green
}
exit 0


