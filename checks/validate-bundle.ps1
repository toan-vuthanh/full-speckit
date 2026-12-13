[CmdletBinding()]
param(
    [string]$StarterPath
)

$ErrorActionPreference = "Stop"
# $PSScriptRoot is empty inside param() defaults under 'powershell -File' on 5.1.
if (-not $StarterPath) { $StarterPath = Split-Path $PSScriptRoot -Parent }
$root = [IO.Path]::GetFullPath($StarterPath)
$lockPath = Join-Path $root "extensions.lock.json"
$bundlePath = Join-Path $root "bundle.yml"
$versionPath = Join-Path $root "VERSION"
$prerequisiteLockPath = Join-Path $root "prerequisites.lock.json"
$failures = @()

foreach ($requiredFile in @("bootstrap.ps1", "bootstrap.sh", "install.ps1", "install.sh", "upgrade-bundle.ps1", "build-offline-bundle.ps1", "build-offline-bundle.sh", "lib/manifest.ps1", "lib/tree_hash.py", "lib/remove_project.py", "uninstall.sh", "uninstall.ps1", "requirements/offline-win_amd64.txt", "requirements/offline-macosx_11_0_arm64.txt", "requirements/offline-macosx_11_0_x86_64.txt", "prerequisites.lock.json", "extensions.lock.json", "bundle.yml", "VERSION", "docs/MULTI-AGENT.md", "docs/AGENTS.md", "branding/banner.ps1", "branding/banner.sh", "agents/install-agents.ps1", "agents/install_agents.py", "agents/shared/common.md", "agents/shared/runtime-claude.md", "agents/shared/runtime-copilot.md", "agents/shared/runtime-codex.md", "harness/harness.json", "harness/hooks/harness_hook.py", "harness/hooks/run-hook.sh", "harness/run_workflow.py", "docs/HARNESS.md", "lib/profile_bundle.py", "docs/WORKFLOW.md", "tools/trace.py", "tools/ops.py", "tools/env_check.py", "tools/fleet.py", "tools/templates/project-memory.md", "ci/github/speckit-trace.yml", "docs/LIFECYCLE.md")) {
    if (-not (Test-Path -LiteralPath (Join-Path $root $requiredFile))) {
        $failures += "Missing required bundle file: $requiredFile"
    }
}
if (Test-Path -LiteralPath (Join-Path $root "lib/manifest.ps1")) { . (Join-Path $root "lib/manifest.ps1") }

# Bundle-owned text files (third-party vendor copies and the offline payload are excluded).
$textExtensions = @(".ps1", ".sh", ".py", ".md", ".json", ".yml", ".yaml", ".txt", ".toml")
$ownedTextFiles = @(Get-ChildItem -LiteralPath $root -Recurse -File -Force |
    Where-Object { $_.Extension -in $textExtensions -and $_.FullName.Substring($root.Length) -notmatch '^[\\/](\.git|vendor|dist)([\\/]|$)' })
foreach ($textFile in $ownedTextFiles) {
    $relative = $textFile.FullName.Substring($root.Length + 1).Replace('\', '/')
    $bytes = [IO.File]::ReadAllBytes($textFile.FullName)
    # Escape sequences such as "\b" inside double-quoted strings silently turn into control characters.
    $controlBytes = @($bytes | Where-Object { $_ -lt 32 -and $_ -notin 9, 10, 13 })
    if ($controlBytes.Count -gt 0) { $failures += "$relative contains $($controlBytes.Count) control character(s)" }
    if ($textFile.Extension -eq ".ps1") {
        $hasBom = $bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF
        # Windows PowerShell 5.1 reads BOM-less scripts as ANSI and corrupts non-ASCII text.
        if (-not $hasBom -and ($bytes | Where-Object { $_ -gt 127 } | Select-Object -First 1)) { $failures += "$relative has non-ASCII text but no UTF-8 BOM" }
    }
}

$lock = Get-Content $lockPath -Raw | ConvertFrom-Json
$lockIds = @($lock.extensions | ForEach-Object { $_.id })
if (($lockIds | Select-Object -Unique).Count -ne $lockIds.Count) { $failures += "Duplicate extension IDs in extensions.lock.json" }
# Supply chain: Git pins name an exact commit (tags can move), and every folder installed offline
# matches the content hash recorded when it was mirrored (lib/tree_hash.py, Get-TreeSha256).
foreach ($entry in $lock.extensions) {
    if (Test-LockBundled $entry) { continue }
    if (-not ($entry.PSObject.Properties["commit"] -and [string]$entry.commit -match '^[0-9a-f]{40}$')) {
        $failures += "extensions.lock.json: '$($entry.id)' has no 40-character commit SHA for $($entry.ref)"
    }
    $offlineFolder = Get-LockOfflineSource $entry
    if (-not $offlineFolder) { continue }
    if (-not ($entry.PSObject.Properties["contentSha256"] -and $entry.contentSha256)) {
        $failures += "extensions.lock.json: '$($entry.id)' has no contentSha256 for $offlineFolder"
        continue
    }
    $offlinePath = Join-Path $root $offlineFolder
    if (Test-Path -LiteralPath $offlinePath) {
        $actualContent = Get-TreeSha256 $offlinePath
        if ($actualContent -ne ([string]$entry.contentSha256).ToLowerInvariant()) {
            $failures += "$offlineFolder does not match contentSha256 of '$($entry.id)' in extensions.lock.json (got $actualContent)"
        }
    }
}

$profiles = Get-ChildItem (Join-Path $root "profiles") -Filter "*.txt"
foreach ($profile in $profiles) {
    $ids = @(Get-Content $profile.FullName | ForEach-Object { $_.Trim() } | Where-Object { $_ -and -not $_.StartsWith("#") })
    if (($ids | Select-Object -Unique).Count -ne $ids.Count) { $failures += "Duplicate IDs in profile $($profile.BaseName)" }
    foreach ($id in $ids) { if ($id -notin $lockIds) { $failures += "Unknown extension '$id' in profile $($profile.BaseName)" } }
}

$fullProfile = @(Get-Content (Join-Path $root "profiles/full-governed.txt") | ForEach-Object { $_.Trim() } | Where-Object { $_ -and -not $_.StartsWith("#") })
$missingFromFull = @($lockIds | Where-Object { $_ -notin $fullProfile })
$extraInFull = @($fullProfile | Where-Object { $_ -notin $lockIds })
if ($missingFromFull.Count -gt 0) { $failures += "full-governed is missing: $($missingFromFull -join ', ')" }
if ($extraInFull.Count -gt 0) { $failures += "full-governed has unknown IDs: $($extraInFull -join ', ')" }

$bundleText = Get-Content $bundlePath -Raw
$version = (Get-Content $versionPath -Raw).Trim()
if ($bundleText -notmatch ('(?m)^  version:\s*["'']?{0}["'']?\s*$' -f [regex]::Escape($version))) { $failures += "VERSION does not match bundle.yml" }
foreach ($integration in @("claude", "copilot", "codex")) {
    if ($bundleText -notmatch ("(?m)^    - {0}\s*$" -f [regex]::Escape($integration))) {
        $failures += "bundle.yml is missing supported integration: $integration"
    }
}
if ($bundleText -notmatch '(?m)^  skill_namespace:\s*speckit\s*$') {
    $failures += "bundle.yml skill namespace must be speckit"
}
if ($bundleText -notmatch '(?m)^  default_integration:\s*codex\s*$') {
    $failures += "bundle.yml default integration must be codex"
}

foreach ($extension in $lock.extensions) {
    $pattern = '(?ms)^    - id:\s*{0}\s*\r?\n      version:\s*["'']?{1}["'']?\s*$' -f [regex]::Escape($extension.id), [regex]::Escape($extension.version)
    if ($bundleText -notmatch $pattern) { $failures += "bundle.yml pin mismatch: $($extension.id)@$($extension.version)" }
}

# Every pin must be installable offline: a patched source, a pristine mirror of
# the same version, or an extension bundled with the Spec Kit CLI. The only
# exception is an 'onlineOnly' pin, which is not redistributed and clones its tag. The skill list
# must match the primary command skills Spec Kit generates from that manifest.
foreach ($extension in $lock.extensions) {
    $offlineSource = Get-LockOfflineSource $extension
    if (Test-LockBundled $extension) {
        if ($offlineSource) { $failures += "Bundled extension '$($extension.id)' must not declare a source or mirror" }
        if (@($extension.skills).Count -eq 0) { $failures += "Bundled extension '$($extension.id)' has no skills in extensions.lock.json" }
        continue
    }
    if (Test-LockOnlineOnly $extension) {
        if ($offlineSource) { $failures += "Online-only extension '$($extension.id)' must not declare a source or mirror" }
        if (-not ($extension.repository -and $extension.ref)) { $failures += "Online-only extension '$($extension.id)' needs a repository and ref" }
        if (-not $extension.onlineOnly.reason) { $failures += "Online-only extension '$($extension.id)' needs onlineOnly.reason" }
        if (@($extension.skills).Count -eq 0) { $failures += "Online-only extension '$($extension.id)' has no skills in extensions.lock.json" }
        if (Test-Path -LiteralPath (Join-Path $root "vendor/mirror/extensions/$($extension.id)")) { $failures += "Online-only extension '$($extension.id)' must not be mirrored in vendor/mirror" }
        continue
    }
    if (-not $offlineSource) { $failures += "Extension '$($extension.id)' has no offline source; add a 'mirror' (build-offline-bundle.ps1 -RefreshMirrors)"; continue }
    $sourceManifest = Read-ExtensionManifest (Join-Path (Join-Path $root $offlineSource) "extension.yml")
    if (-not $sourceManifest) { $failures += "Offline source of '$($extension.id)' is missing: $offlineSource"; continue }
    if ($sourceManifest.Id -ne $extension.id) { $failures += "$offlineSource declares extension id '$($sourceManifest.Id)', expected '$($extension.id)'" }
    if ($sourceManifest.Version -ne $extension.version) { $failures += "$offlineSource holds $($extension.id) v$($sourceManifest.Version), but extensions.lock.json pins v$($extension.version)" }
    $lockSkills = @($extension.skills | Sort-Object -Unique)
    if ((@($sourceManifest.Skills) -join ",") -ne ($lockSkills -join ",")) {
        $failures += "Skills of '$($extension.id)' in extensions.lock.json differ from $offlineSource; run .\upgrade-bundle.ps1 -RefreshSkills -SkipCore"
    }
}

foreach ($scriptFile in @($ownedTextFiles | Where-Object { $_.Extension -eq ".ps1" })) {
    $tokens = $null; $parseErrors = $null
    [Management.Automation.Language.Parser]::ParseFile($scriptFile.FullName, [ref]$tokens, [ref]$parseErrors) | Out-Null
    if ($parseErrors) { $failures += "$($scriptFile.FullName.Substring($root.Length + 1)) has syntax errors: $($parseErrors -join '; ')" }
}

$helpCases = @(
    @{ File = "install.ps1"; Usage = '.\install.ps1' },
    @{ File = "bootstrap.ps1"; Usage = '.\bootstrap.ps1' },
    @{ File = "upgrade-bundle.ps1"; Usage = '.\upgrade-bundle.ps1' }
)
# Banner blocks, built from code points so this check survives an ANSI read.
$bannerBlock = [string]::new([char]0x2588, 4)
foreach ($helpCase in $helpCases) {
    $helpScript = Join-Path $root $helpCase.File
    try {
        $helpOutput = & $helpScript -Help *>&1 | Out-String
        if ($helpOutput -notmatch ('(?m)^Usage:\s*$') -or $helpOutput -notmatch [regex]::Escape($helpCase.Usage)) {
            $failures += "$($helpCase.File) -Help does not display its usage"
        }
        if ($helpOutput.Contains($bannerBlock) -or $helpOutput -match 'Spec-Driven Delivery Toolkit v') {
            $failures += "$($helpCase.File) -Help must exit before banner or installation logic"
        }
    }
    catch {
        $failures += "$($helpCase.File) -Help failed: $($_.Exception.Message)"
    }
}

if (Test-Path -LiteralPath $prerequisiteLockPath) {
    try {
        $prerequisiteLock = Get-Content $prerequisiteLockPath -Raw | ConvertFrom-Json
        if (-not $prerequisiteLock.specifyCli.version -or -not $prerequisiteLock.specifyCli.minimumVersion) {
            $failures += "prerequisites.lock.json is missing Spec Kit version pins"
        }
        elseif ([version]$prerequisiteLock.specifyCli.version -lt [version]$prerequisiteLock.specifyCli.minimumVersion) {
            $failures += "Pinned Spec Kit version is below the declared minimum"
        }
        if (-not $prerequisiteLock.git.wingetId -or -not $prerequisiteLock.uv.wingetId) {
            $failures += "prerequisites.lock.json is missing WinGet package IDs"
        }
        foreach ($integration in @("claude", "copilot", "codex")) {
            if (-not $prerequisiteLock.agents.$integration) {
                $failures += "prerequisites.lock.json is missing agent metadata: $integration"
            }
        }
    }
    catch {
        $failures += "prerequisites.lock.json is invalid: $($_.Exception.Message)"
    }
}

# Core Spec Kit skills; every other skill must be namespaced by an extension ID.
$coreSkills = @()
if ($prerequisiteLock) { $coreSkills = @($prerequisiteLock.specifyCli.coreSkills) }
if ($coreSkills.Count -eq 0) {
    $failures += "prerequisites.lock.json has no specifyCli.coreSkills; run .\upgrade-bundle.ps1 -RefreshSkills"
}
function Get-SkillExtension([string]$SkillName) {
    # "" = core skill, extension ID = owner, $null = unknown. Exact names only:
    # a prefix match would accept typos such as speckit-tinyspec.
    if ($SkillName -in $coreSkills) { return "" }
    $owner = $lock.extensions | Where-Object { $SkillName -in @($_.skills) } | Select-Object -First 1
    if ($owner) { return $owner.id }
    return $null
}
$agentDefinitionsDir = Join-Path $root "agents/definitions"
foreach ($profile in $profiles) {
    $agentListPath = Join-Path $root ("agents/profiles/{0}" -f $profile.Name)
    if (-not (Test-Path -LiteralPath $agentListPath)) { $failures += "Missing agent list for profile $($profile.BaseName)"; continue }
    $profileExtensions = @(Get-Content $profile.FullName | ForEach-Object { $_.Trim() } | Where-Object { $_ -and -not $_.StartsWith("#") })
    $agentIds = @(Get-Content $agentListPath | ForEach-Object { $_.Trim() } | Where-Object { $_ -and -not $_.StartsWith("#") })
    if ("speckit-flow-$($profile.BaseName)" -notin $agentIds) { $failures += "Profile $($profile.BaseName) does not install its flow agent" }
    foreach ($agentId in $agentIds) {
        $definitionPath = Join-Path $agentDefinitionsDir "$agentId.md"
        if (-not (Test-Path -LiteralPath $definitionPath)) { $failures += "Unknown agent '$agentId' in agent list $($profile.BaseName)"; continue }
        # Flow agents run a profile's workflow, so they may only call skills that profile installs.
        if ($agentId -ne "speckit-flow-$($profile.BaseName)") { continue }
        $definitionText = [IO.File]::ReadAllText($definitionPath)
        foreach ($skill in ([regex]::Matches($definitionText, '\{\{INVOKE\}\}(speckit-[a-z0-9-]+)') | ForEach-Object { $_.Groups[1].Value } | Select-Object -Unique)) {
            $owner = Get-SkillExtension $skill
            if ($owner -and $owner -notin $profileExtensions) { $failures += "Flow agent $agentId calls $skill but profile $($profile.BaseName) does not install '$owner'" }
        }
    }
}
if (-not (Select-String -LiteralPath (Join-Path $root "agents/profiles/full-governed.txt") -Pattern '^speckit-flow-orchestrator$' -Quiet)) {
    $failures += "full-governed must install speckit-flow-orchestrator"
}
foreach ($definition in Get-ChildItem $agentDefinitionsDir -Filter "*.md") {
    $definitionText = [IO.File]::ReadAllText($definition.FullName).Replace("`r`n", "`n")
    if ($definitionText -notmatch '^---\n(?<front>[\s\S]*?)\n---\n') { $failures += "Agent $($definition.BaseName) has no frontmatter"; continue }
    $front = $Matches.front
    if ($front -notmatch ('(?m)^name:\s*{0}\s*$' -f [regex]::Escape($definition.BaseName))) { $failures += "Agent $($definition.BaseName) frontmatter name must match its file name" }
    if ($front -notmatch '(?m)^description:\s*"[^"]+"\s*$') { $failures += "Agent $($definition.BaseName) needs a one-line double-quoted description without inner quotes" }
    if ($definitionText.Contains("'''")) { $failures += "Agent $($definition.BaseName) contains ''' which breaks Codex TOML rendering" }
    foreach ($skill in ([regex]::Matches($definitionText, '\{\{INVOKE\}\}(speckit-[a-z0-9-]+)') | ForEach-Object { $_.Groups[1].Value } | Select-Object -Unique)) {
        if ($null -eq (Get-SkillExtension $skill)) { $failures += "Agent $($definition.BaseName) references unknown skill $skill" }
    }
}

$harnessPath = Join-Path $root "harness/harness.json"
try {
    $harness = Get-Content $harnessPath -Raw -Encoding UTF8 | ConvertFrom-Json
    $tierOrder = @($harness.tierOrder)
    if ($tierOrder.Count -eq 0) { $failures += "harness.json tierOrder is empty" }
    if ($harness.defaultTier -notin $tierOrder) { $failures += "harness.json defaultTier is not in tierOrder" }
    foreach ($tier in $tierOrder) {
        $tierSpec = $harness.tiers.$tier
        if (-not $tierSpec) { $failures += "harness.json tier '$tier' has no definition"; continue }
        foreach ($integration in @("claude", "copilot", "codex")) {
            if (-not $tierSpec.PSObject.Properties[$integration]) { $failures += "harness.json tier '$tier' has no '$integration' settings" }
        }
    }
    $definitionIds = @(Get-ChildItem $agentDefinitionsDir -Filter "*.md" | ForEach-Object { $_.BaseName })
    foreach ($agentId in $definitionIds) {
        $agentTier = $harness.agents.$agentId.tier
        if (-not $agentTier) { $failures += "harness.json has no tier for agent $agentId" }
        elseif ($agentTier -notin $tierOrder) { $failures += "harness.json agent $agentId uses unknown tier '$agentTier'" }
    }
    foreach ($agentProperty in $harness.agents.PSObject.Properties) {
        if ($agentProperty.Name -notin $definitionIds) { $failures += "harness.json configures unknown agent $($agentProperty.Name)" }
    }
    foreach ($tierProperty in $harness.skillTiers.PSObject.Properties) {
        if ($tierProperty.Name -notin $tierOrder) { $failures += "harness.json skillTiers uses unknown tier '$($tierProperty.Name)'" }
    }
    $policyKeys = @("id", "description", "enabled", "agents", "profiles", "integrations", "tier", "budget", "access", "mcp", "tools", "audit", "instructions")
    $accessKeys = @("writePaths", "denyReadPaths", "denyWritePaths", "outsideWritePaths")
    $runtimeKeys = @("hookPython", "hookTimeout", "failClosed", "failClosedProfiles", "claudeSessionDeny")
    $unknownRuntime = @($harness.runtime.PSObject.Properties.Name | Where-Object { $_ -notin $runtimeKeys })
    if ($unknownRuntime.Count -gt 0) { $failures += "harness.json runtime has unknown keys: $($unknownRuntime -join ', ')" }
    $hookTimeout = $harness.runtime.hookTimeout
    if ($null -ne $hookTimeout -and -not (($hookTimeout -is [int] -or $hookTimeout -is [long]) -and $hookTimeout -ge 1 -and $hookTimeout -le 600)) { $failures += "harness.json runtime.hookTimeout must be a whole number of seconds from 1 to 600" }
    foreach ($closedProfile in @($harness.runtime.failClosedProfiles)) {
        if ($closedProfile -and -not (Test-Path -LiteralPath (Join-Path $root "profiles/$closedProfile.txt"))) { $failures += "harness.json runtime.failClosedProfiles uses unknown profile '$closedProfile'" }
    }
    if ($harness.workflowRuns) {
        $runKeys = @("isolation", "worktreeDir", "branchPrefix", "allowNetwork", "denyCommands")
        $unknownRuns = @($harness.workflowRuns.PSObject.Properties.Name | Where-Object { $_ -notin $runKeys })
        if ($unknownRuns.Count -gt 0) { $failures += "harness.json workflowRuns has unknown keys: $($unknownRuns -join ', ')" }
        if ($harness.workflowRuns.isolation -and $harness.workflowRuns.isolation -notin @("worktree", "in-place")) { $failures += "harness.json workflowRuns.isolation must be 'worktree' or 'in-place'" }
    }
    $policyIds = @()
    foreach ($policy in @($harness.policies)) {
        if (-not $policy.id -or $policy.id -in $policyIds) { $failures += "harness.json policy id missing or duplicated: $($policy.id)" }
        $policyIds += $policy.id
        $unknownKeys = @($policy.PSObject.Properties.Name | Where-Object { $_ -notin $policyKeys })
        if ($unknownKeys.Count -gt 0) { $failures += "harness.json policy '$($policy.id)' has unknown keys: $($unknownKeys -join ', ')" }
        if ($policy.access) {
            $unknownAccess = @($policy.access.PSObject.Properties.Name | Where-Object { $_ -notin $accessKeys })
            if ($unknownAccess.Count -gt 0) { $failures += "harness.json policy '$($policy.id)' access has unknown keys: $($unknownAccess -join ', ')" }
        }
        foreach ($policyTier in @($policy.tier, $policy.budget.maxTier)) {
            if ($policyTier -and $policyTier -notin $tierOrder) { $failures += "harness.json policy '$($policy.id)' uses unknown tier '$policyTier'" }
        }
        foreach ($policyProfile in @($policy.profiles)) {
            if ($policyProfile -and -not (Test-Path -LiteralPath (Join-Path $root "profiles/$policyProfile.txt"))) { $failures += "harness.json policy '$($policy.id)' uses unknown profile '$policyProfile'" }
        }
    }
}
catch {
    $failures += "harness.json is invalid: $($_.Exception.Message)"
}

# Profile bundles: bundles/<profile>/bundle.yml, the presets and workflows they pin, and
# their workflow overlays. Every dispatched command must come from Spec Kit core or from
# an extension the same profile installs, otherwise the step fails at run time.
function Get-CommandOwner([string]$Command) {
    # "" = core command, extension ID = owner, $null = unknown.
    if ($Command -notmatch '^speckit\.([a-z0-9-]+)(?:\.([a-z0-9-]+))?$') { return $null }
    if (-not $Matches[2]) { if ("speckit-$($Matches[1])" -in $coreSkills) { return "" } else { return $null } }
    $owner = $Matches[1]
    $entry = $lock.extensions | Where-Object { $_.id -eq $owner } | Select-Object -First 1
    if ($entry -and "speckit-$owner-$($Matches[2])" -in @($entry.skills)) { return $owner }
    return $null
}
function Get-WorkflowStepIds([string]$Path) {
    $ids = @(); $inSteps = $false
    foreach ($line in [IO.File]::ReadAllLines($Path)) {
        if ($line -match '^([A-Za-z_][\w-]*):') { $inSteps = ($Matches[1] -eq "steps"); continue }
        if ($inSteps -and $line -match '^\s{2}-\s*id:\s*["'']?([\w.-]+)') { $ids += $Matches[1] }
    }
    return $ids
}
# Workflows packaged inside the installed Spec Kit CLI (bugfix, assess) are checked when found.
$corePackWorkflows = $null
if (Get-Command uv -ErrorAction SilentlyContinue) {
    $uvToolDir = (& uv tool dir 2>$null | Out-String).Trim()
    if ($uvToolDir -and (Test-Path -LiteralPath (Join-Path $uvToolDir "specify-cli"))) {
        $corePackWorkflows = Get-ChildItem -LiteralPath (Join-Path $uvToolDir "specify-cli") -Recurse -Directory -Filter "workflows" -ErrorAction SilentlyContinue |
            Where-Object { $_.Parent.Name -eq "core_pack" } | Select-Object -First 1 -ExpandProperty FullName
    }
}
if (-not $corePackWorkflows) { Write-Warning "Spec Kit CLI core_pack not found; CLI-packaged workflows (bugfix, assess) were not checked." }

foreach ($profile in $profiles) {
    $profileName = $profile.BaseName
    $profileBundleDir = Join-Path $root "bundles/$profileName"
    $profileBundle = Read-BundleManifest (Join-Path $profileBundleDir "bundle.yml")
    if (-not $profileBundle) { $failures += "Missing profile bundle: bundles/$profileName/bundle.yml"; continue }
    if ($profileBundle.Id -ne "full-speckit-$profileName") { $failures += "bundles/$profileName id must be full-speckit-$profileName" }
    if ($profileBundle.Version -ne $version) { $failures += "bundles/$profileName version $($profileBundle.Version) does not match VERSION $version" }
    $profileExtensions = @(Get-Content $profile.FullName | ForEach-Object { $_.Trim() } | Where-Object { $_ -and -not $_.StartsWith("#") })
    $bundleExtensionIds = @($profileBundle.Extensions | ForEach-Object { $_.Id })
    $notInBundle = @($profileExtensions | Where-Object { $_ -notin $bundleExtensionIds })
    $notInProfile = @($bundleExtensionIds | Where-Object { $_ -notin $profileExtensions })
    if ($notInBundle.Count -gt 0) { $failures += "bundles/$profileName is missing extensions of profile ${profileName}: $($notInBundle -join ', ')" }
    if ($notInProfile.Count -gt 0) { $failures += "bundles/$profileName lists extensions outside profile ${profileName}: $($notInProfile -join ', ')" }
    foreach ($bundleExtension in $profileBundle.Extensions) {
        $pin = ($lock.extensions | Where-Object { $_.id -eq $bundleExtension.Id } | Select-Object -First 1).version
        if ($pin -and $bundleExtension.Version -ne $pin) { $failures += "bundles/$profileName pins $($bundleExtension.Id)@$($bundleExtension.Version), extensions.lock.json pins $pin" }
    }
    foreach ($preset in $profileBundle.Presets) {
        $presetManifestPath = Join-Path $root "presets/$($preset.Id)/preset.yml"
        if (-not (Test-Path -LiteralPath $presetManifestPath)) { $failures += "bundles/$profileName requires preset $($preset.Id), missing from presets/"; continue }
        $presetText = [IO.File]::ReadAllText($presetManifestPath)
        if ($presetText -notmatch ('(?m)^  version:\s*["'']?{0}["'']?\s*$' -f [regex]::Escape($preset.Version))) { $failures += "bundles/$profileName pins preset $($preset.Id)@$($preset.Version), presets/$($preset.Id)/preset.yml differs" }
        foreach ($templateFile in [regex]::Matches($presetText, '(?m)^\s+file:\s*["'']?([^"''\s]+)') | ForEach-Object { $_.Groups[1].Value }) {
            if (-not (Test-Path -LiteralPath (Join-Path $root "presets/$($preset.Id)/$templateFile"))) { $failures += "preset $($preset.Id) references missing file $templateFile" }
        }
    }
    $workflowSteps = @{}
    foreach ($workflow in $profileBundle.Workflows) {
        $workflowPath = Join-Path $root "workflows/$($workflow.Id)/workflow.yml"
        $location = "workflows/$($workflow.Id)"
        if (-not (Test-Path -LiteralPath $workflowPath)) {
            if (-not $corePackWorkflows) { continue }
            $workflowPath = Join-Path $corePackWorkflows "$($workflow.Id)/workflow.yml"
            $location = "Spec Kit CLI workflow $($workflow.Id)"
            if (-not (Test-Path -LiteralPath $workflowPath)) { $failures += "bundles/$profileName requires workflow $($workflow.Id), found neither in workflows/ nor in the Spec Kit CLI"; continue }
        }
        $workflowManifest = Read-WorkflowManifest $workflowPath
        if ($workflowManifest.Version -ne $workflow.Version) { $failures += "bundles/$profileName pins workflow $($workflow.Id)@$($workflow.Version), $location is v$($workflowManifest.Version)" }
        foreach ($command in $workflowManifest.Commands) {
            $owner = Get-CommandOwner $command
            if ($null -eq $owner) { $failures += "$location dispatches unknown command $command" }
            elseif ($owner -and $owner -notin $profileExtensions) { $failures += "bundles/$profileName installs workflow $($workflow.Id), which runs $command, but profile $profileName does not install '$owner'" }
        }
        $workflowSteps[$workflow.Id] = @(Get-WorkflowStepIds $workflowPath)
    }
    $overlayDir = Join-Path $profileBundleDir "overlays"
    foreach ($overlay in @(if (Test-Path -LiteralPath $overlayDir) { Get-ChildItem -LiteralPath $overlayDir -Filter "*.yml" -File })) {
        $overlayLabel = "bundles/$profileName/overlays/$($overlay.Name)"
        $overlayText = [IO.File]::ReadAllText($overlay.FullName)
        $extends = if ($overlayText -match '(?m)^extends:\s*["'']?([\w.-]+)') { $Matches[1] } else { $null }
        if ($overlayText -notmatch '(?m)^id:\s*\S') { $failures += "$overlayLabel has no id" }
        if (-not $extends -or -not $workflowSteps.ContainsKey($extends)) { $failures += "$overlayLabel extends '$extends', which bundles/$profileName does not install from workflows/"; continue }
        foreach ($target in [regex]::Matches($overlayText, '(?m)^\s*-\s*(?:insert_before|insert_after|replace|remove):\s*["'']?([\w.-]+)') | ForEach-Object { $_.Groups[1].Value }) {
            if ($target -notin $workflowSteps[$extends]) { $failures += "$overlayLabel targets step '$target', which $extends does not define" }
        }
        $insertedIds = @([regex]::Matches($overlayText, '(?m)^\s{6}id:\s*["'']?([\w.-]+)') | ForEach-Object { $_.Groups[1].Value })
        foreach ($duplicate in @($insertedIds + $workflowSteps[$extends] | Group-Object | Where-Object { $_.Count -gt 1 })) { $failures += "$overlayLabel step id '$($duplicate.Name)' is not unique" }
        foreach ($command in [regex]::Matches($overlayText, '(?m)^\s+command:\s*["'']?([\w.-]+)') | ForEach-Object { $_.Groups[1].Value }) {
            $owner = Get-CommandOwner $command
            if ($null -eq $owner) { $failures += "$overlayLabel dispatches unknown command $command" }
            elseif ($owner -and $owner -notin $profileExtensions) { $failures += "$overlayLabel runs $command but profile $profileName does not install '$owner'" }
        }
    }
}

if (Get-Command specify -ErrorAction SilentlyContinue) {
    $nativeValidation = & specify bundle validate --path $root --offline 2>&1 | Out-String
    if ($LASTEXITCODE -ne 0) { $failures += "Native bundle validation failed: $nativeValidation" }
}
else {
    $failures += "The Spec Kit CLI ('specify') is not on PATH, so 'specify bundle validate' could not run. Install the pinned CLI first."
}

$profileCounts = @{}
foreach ($profile in $profiles) { $profileCounts[$profile.BaseName] = @(Get-Content $profile.FullName | Where-Object { $_.Trim() -and -not $_.Trim().StartsWith("#") }).Count }
if ($failures.Count -gt 0) {
    Write-Host "Bundle validation failed:" -ForegroundColor Red
    $failures | ForEach-Object { Write-Host "  - $_" }
    exit 1
}
Write-Host "Bundle validation passed: $($lockIds.Count) pinned extensions across $($profiles.Count) profiles." -ForegroundColor Green
$profileCounts.GetEnumerator() | Sort-Object Name | ForEach-Object { Write-Host ("  {0}: {1}" -f $_.Name, $_.Value) }
exit 0
