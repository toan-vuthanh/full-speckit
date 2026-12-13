[CmdletBinding()]
param(
    [switch]$Apply,
    [switch]$RefreshSkills,
    [string[]]$Only,
    [switch]$SkipCore,
    [switch]$AllowBreaking,
    [switch]$AllowMajor,
    [string]$BundleVersion,
    [string]$CoreRepository = "https://github.com/github/spec-kit",
    [string]$CatalogUrl = "https://raw.githubusercontent.com/github/spec-kit/main/extensions/catalog.community.json",
    [switch]$SkipValidation,
    [string[]]$AcceptRepositoryMove = @(),
    [Alias("h")]
    [switch]$Help
)

$ErrorActionPreference = "Stop"
$starterRoot = $PSScriptRoot

function Show-UpgradeHelp {
    Write-Host @"
Full Speckit Starter - bundle upgrade (maintainer)

Usage:
  .\upgrade-bundle.ps1 [-Apply] [-Only <ids>] [options]
  .\upgrade-bundle.ps1 -RefreshSkills

Checks the community for newer releases of the Spec Kit CLI (tags of
github/spec-kit) and of every pinned extension (repository tags and the
community catalog). For each newer release it reads the manifest and reports
the impact on bundle agents, flows and harness. Nothing is written unless
-Apply or -RefreshSkills is supplied.

Status values:
  upgrade      Safe to apply.
  breaking     Drops skills that agents or harness.json still call.
  major        New major release (or a new minor while the major is 0).
               Needs -AllowMajor.
  blocked      Needs a newer Spec Kit CLI than the bundle will pin.
  held         Pinned on purpose ("hold" in extensions.lock.json).
  vendored     Patched copy in vendor/extensions; upgrade by hand.
  bundled      Ships inside the Spec Kit CLI; follows the core pin.

Options:
  -Apply                     Write the new pins to prerequisites.lock.json,
                             extensions.lock.json, bundle manifests, VERSION
                             and docs, and re-snapshot vendor/mirror for every
                             upgraded extension. The files are backed up to the
                             temp folder (speckit-upgrade-backup/<time>/) first
                             and restored automatically if anything fails.
  -RefreshSkills             Re-read the skill lists of the current pins into
                             the lock files without changing any version.
                             Extensions are read from vendor/ (offline); core
                             and bundled extensions from github/spec-kit.
  -Only <ids>                Limit to these extension IDs. Add 'core' to
                             include the Spec Kit CLI.
  -SkipCore                  Do not check or upgrade the Spec Kit CLI pin.
  -AllowBreaking             Also apply 'breaking' upgrades. Update the
                             affected agents/harness entries afterwards.
  -AllowMajor                Also apply 'major' upgrades. A release that is
                             both major and breaking needs both switches.
  -BundleVersion <version>   New bundle version. Default: major bump when the
                             CLI requirement changes, otherwise minor bump.
  -CoreRepository <url>      Spec Kit repository. Default: github/spec-kit.
  -CatalogUrl <url>          Community extension catalog URL.
  -SkipValidation            Do not run checks/validate-bundle.ps1 afterwards.
  -AcceptRepositoryMove <ids> Follow the community catalog when it lists another
                             repository for these extensions. Without it a move
                             is only reported and the pinned repository is kept.

Help:
  -Help, -h                  Show this help and exit.

Examples:
  .\upgrade-bundle.ps1
  .\upgrade-bundle.ps1 -Apply
  .\upgrade-bundle.ps1 -Only core,bugfix,ripple -Apply
  .\upgrade-bundle.ps1 -Only core -Apply -AllowMajor
  .\upgrade-bundle.ps1 -RefreshSkills
"@
}

if ($Help) {
    Show-UpgradeHelp
    return
}
if ($Apply -and $RefreshSkills) {
    throw "-Apply and -RefreshSkills cannot be combined. Run -RefreshSkills first."
}

$lockPath = Join-Path $starterRoot "extensions.lock.json"
$prerequisiteLockPath = Join-Path $starterRoot "prerequisites.lock.json"
$bundlePath = Join-Path $starterRoot "bundle.yml"
$versionPath = Join-Path $starterRoot "VERSION"
. (Join-Path $starterRoot "lib/manifest.ps1")

function Write-Step([string]$Message) {
    Write-Host ("[Full Speckit upgrade] {0}" -f $Message) -ForegroundColor Cyan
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
    # The leading comma keeps an empty result from collapsing to $null.
    return ,[string[]]@(@($nativeOutput) | Where-Object { $_ -isnot [Management.Automation.ErrorRecord] } | ForEach-Object { $_.ToString() })
}

function ConvertTo-SemVer([string]$Value) {
    # Stable releases only; pre-release and dev suffixes are ignored.
    if ($Value -match '^v?(\d+)\.(\d+)\.(\d+)$') {
        return [version]("{0}.{1}.{2}" -f $Matches[1], $Matches[2], $Matches[3])
    }
    return $null
}

function Test-MajorChange([version]$Current, [version]$Latest) {
    if ($Latest.Major -ne $Current.Major) { return $true }
    # SemVer: while the major is 0, a minor bump may break compatibility.
    return ($Current.Major -eq 0 -and $Latest.Minor -ne $Current.Minor)
}

function Test-UpgradeApplicable([string]$Status, [bool]$IsMajor) {
    if ($Status -notin @("upgrade", "breaking", "major")) { return $false }
    if ($IsMajor -and -not $AllowMajor) { return $false }
    if ($Status -eq "breaking" -and -not $AllowBreaking) { return $false }
    return $true
}

function Get-MinimumRequirement([string]$Requirement) {
    if ($Requirement -match '>=\s*v?(\d+)\.(\d+)\.(\d+)') {
        return [version]("{0}.{1}.{2}" -f $Matches[1], $Matches[2], $Matches[3])
    }
    return $null
}

function Get-LatestTag([string]$Repository) {
    $lines = Get-NativeOutput "git" @("ls-remote", "--tags", "--refs", $Repository)
    if ($null -eq $lines) { return $null }
    $latest = $null
    foreach ($line in $lines) {
        if ($line -notmatch 'refs/tags/(\S+)$') { continue }
        $tag = $Matches[1]
        $semver = ConvertTo-SemVer $tag
        if ($semver -and (-not $latest -or $semver -gt $latest.Version)) {
            $latest = [pscustomobject]@{ Ref = $tag; Version = $semver }
        }
    }
    return $latest
}

function Get-CommunityCatalog {
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $catalog = Invoke-RestMethod -Uri $CatalogUrl -TimeoutSec 60 -UseBasicParsing
        return $catalog.extensions
    }
    catch {
        Write-Warning "Community catalog is unavailable ($($_.Exception.Message)); using repository tags only."
        return $null
    }
}

function Remove-Tree([string]$Path) {
    if (-not $Path -or -not (Test-Path -LiteralPath $Path)) { return }
    Get-ChildItem -LiteralPath $Path -Recurse -Force -ErrorAction SilentlyContinue |
        ForEach-Object { if (-not $_.PSIsContainer) { $_.IsReadOnly = $false } }
    Remove-Item -LiteralPath $Path -Recurse -Force
}

function Invoke-WithShallowClone([string]$Name, [string]$Repository, [string]$Ref, [scriptblock]$Reader) {
    $clonePath = Join-Path ([IO.Path]::GetTempPath()) ("full-speckit-upgrade-{0}-{1}" -f $Name, [guid]::NewGuid().ToString("N"))
    try {
        $cloned = Get-NativeOutput "git" @("-c", "advice.detachedHead=false", "clone", "--quiet", "--depth", "1", "--branch", $Ref, $Repository, $clonePath)
        if ($null -eq $cloned -or -not (Test-Path -LiteralPath $clonePath)) { return $null }
        return & $Reader $clonePath
    }
    finally {
        Remove-Tree $clonePath
    }
}

function Get-ExtensionSnapshot([string]$ExtensionId, [string]$Repository, [string]$Ref) {
    return Invoke-WithShallowClone $ExtensionId $Repository $Ref {
        param($Root)
        return Read-ExtensionManifest (Join-Path $Root "extension.yml")
    }
}

function Get-CoreSnapshot([string]$Ref) {
    return Invoke-WithShallowClone "spec-kit" $CoreRepository $Ref {
        param($Root)
        $commandsDir = Join-Path $Root "templates/commands"
        if (-not (Test-Path -LiteralPath $commandsDir)) { return $null }
        $skills = @()
        $deprecated = @()
        foreach ($template in Get-ChildItem -LiteralPath $commandsDir -Filter "*.md" | Sort-Object Name) {
            $skill = "speckit-" + $template.BaseName
            $skills += $skill
            $header = (Get-Content -LiteralPath $template.FullName -TotalCount 10) -join "`n"
            if ($header -match '(?m)^description:\s*["'']?Deprecated') { $deprecated += $skill }
        }
        # Extensions packaged inside the CLI (installable offline with 'specify extension add <id>').
        $bundled = @{}
        $extensionsDir = Join-Path $Root "extensions"
        if (Test-Path -LiteralPath $extensionsDir) {
            foreach ($directory in Get-ChildItem -LiteralPath $extensionsDir -Directory) {
                $manifest = Read-ExtensionManifest (Join-Path $directory.FullName "extension.yml")
                if ($manifest -and $manifest.Id) { $bundled[$manifest.Id] = $manifest }
            }
        }
        # Workflows packaged inside the CLI; profile bundles pin their exact versions.
        $workflows = [ordered]@{}
        $workflowsDir = Join-Path $Root "workflows"
        if (Test-Path -LiteralPath $workflowsDir) {
            foreach ($directory in Get-ChildItem -LiteralPath $workflowsDir -Directory | Sort-Object Name) {
                $workflow = Read-WorkflowManifest (Join-Path $directory.FullName "workflow.yml")
                if ($workflow -and $workflow.Id) { $workflows[$workflow.Id] = $workflow.Version }
            }
        }
        return [pscustomobject]@{ Skills = [string[]]$skills; Deprecated = [string[]]$deprecated; Extensions = $bundled; Workflows = $workflows }
    }
}

function Get-LockEntry([string]$ExtensionId) {
    return $lock.extensions | Where-Object { $_.id -eq $ExtensionId } | Select-Object -First 1
}

function Update-ExtensionMirror([string]$ExtensionId, [string]$Repository, [string]$Ref, [string]$MirrorPath, [string]$ExpectedVersion) {
    # Re-snapshot the pristine mirror at the new tag so offline installs match the lock.
    $destination = Join-Path $starterRoot $MirrorPath
    $staging = Join-Path ([IO.Path]::GetTempPath()) ("full-speckit-mirror-{0}-{1}" -f $ExtensionId, [guid]::NewGuid().ToString("N"))
    try {
        $cloned = Get-NativeOutput "git" @("-c", "advice.detachedHead=false", "clone", "--quiet", "--depth", "1", "--branch", $Ref, $Repository, $staging)
        if ($null -eq $cloned -or -not (Test-Path -LiteralPath $staging)) { throw "Cannot clone $Repository at $Ref to refresh the $ExtensionId mirror." }
        $commit = (@(Get-NativeOutput "git" @("-C", $staging, "rev-parse", "HEAD")) -join "").Trim()
        if ($commit -notmatch '^[0-9a-f]{40}$') { throw "Cannot read the commit of $Repository at $Ref." }
        Remove-Tree (Join-Path $staging ".git")
        $manifest = Read-ExtensionManifest (Join-Path $staging "extension.yml")
        if (-not $manifest -or $manifest.Version -ne $ExpectedVersion) {
            throw "Mirror of $ExtensionId at $Ref declares version '$($manifest.Version)', expected '$ExpectedVersion'."
        }
        Remove-Tree $destination
        New-Item -ItemType Directory -Path (Split-Path $destination -Parent) -Force | Out-Null
        Copy-Item -LiteralPath $staging -Destination $destination -Recurse -Force
        Write-Step "Refreshed mirror $MirrorPath ($ExtensionId $Ref @ $($commit.Substring(0, 12)))"
        return [pscustomobject]@{ Commit = $commit; ContentSha256 = (Get-TreeSha256 $destination) }
    }
    finally {
        Remove-Tree $staging
    }
}

function Get-BundleSkillReferences {
    $references = @()
    foreach ($definition in Get-ChildItem (Join-Path $starterRoot "agents/definitions") -Filter "*.md") {
        $lines = [IO.File]::ReadAllLines($definition.FullName)
        for ($index = 0; $index -lt $lines.Length; $index++) {
            foreach ($match in [regex]::Matches($lines[$index], '\{\{INVOKE\}\}(speckit-[a-z0-9-]*[a-z0-9])')) {
                $references += [pscustomobject]@{ Skill = $match.Groups[1].Value; Location = "agents/definitions/$($definition.Name):$($index + 1)" }
            }
        }
    }
    $harness = Get-Content (Join-Path $starterRoot "harness/harness.json") -Raw -Encoding UTF8 | ConvertFrom-Json
    foreach ($tier in $harness.skillTiers.PSObject.Properties) {
        foreach ($skill in @($tier.Value)) {
            $references += [pscustomobject]@{ Skill = $skill; Location = "harness/harness.json skillTiers.$($tier.Name)" }
        }
    }
    return $references
}

function Get-SkillOwner([string]$Skill) {
    $name = $Skill.TrimEnd('*')
    if ($name -in $coreSkills) { return "core" }
    if (-not $Skill.EndsWith("*")) {
        $exactOwner = $lock.extensions | Where-Object { $name -in @($_.skills) } | Select-Object -First 1
        if ($exactOwner) { return $exactOwner.id }
    }
    return $lockIds | Where-Object { $name.StartsWith("speckit-$_-") } | Sort-Object Length -Descending | Select-Object -First 1
}

function Test-SkillProvided([string]$Skill, [string[]]$Skills) {
    if ($Skill.EndsWith("*")) {
        $prefix = $Skill.TrimEnd('*')
        return [bool]($Skills | Where-Object { $_.StartsWith($prefix) } | Select-Object -First 1)
    }
    return $Skill -in $Skills
}

function Get-SkillImpact([string]$Owner, [string[]]$OldSkills, [string[]]$NewSkills) {
    $notes = @()
    $owned = @($skillReferences | Where-Object { (Get-SkillOwner $_.Skill) -eq $Owner })
    $dropped = @($owned | Where-Object { -not (Test-SkillProvided $_.Skill $NewSkills) })
    foreach ($group in ($dropped | Group-Object Skill | Sort-Object Name)) {
        $notes += "drops $($group.Name), still used at $(@($group.Group | ForEach-Object { $_.Location }) -join ', ')"
    }
    $added = @($NewSkills | Where-Object { $_ -notin $OldSkills })
    if ($added.Count -gt 0) { $notes += "new skills not yet wired into agents/harness: $($added -join ', ')" }
    return [pscustomobject]@{ Breaking = ($dropped.Count -gt 0); Notes = $notes }
}

function Write-TextFile([string]$Path, [string]$Content) {
    [IO.File]::WriteAllText($Path, $Content, [Text.UTF8Encoding]::new($false))
}

function ConvertTo-PlainJson([string]$Json) {
    # Windows PowerShell 5.1 escapes these characters; PowerShell 7 does not.
    # Unescaping keeps the lock files identical whichever shell wrote them.
    return $Json.Replace('\u0027', "'").Replace('\u003c', '<').Replace('\u003e', '>').Replace('\u0026', '&')
}

function Save-ExtensionLock([string]$GeneratedFor, [hashtable]$Plans) {
    # Every existing field (mirror, source, bundled, hold...) is preserved in its
    # original order; a plan only updates the pin, the skills and, for a new
    # snapshot, the mirror path.
    $lockLines = @()
    foreach ($entry in $lock.extensions) {
        $plan = $Plans[$entry.id]
        $record = [ordered]@{ id = $entry.id }
        if ($plan -and $plan.PSObject.Properties["Mirror"] -and $plan.Mirror) { $record.mirror = $plan.Mirror }
        foreach ($property in $entry.PSObject.Properties) {
            if (-not $record.Contains($property.Name)) { $record[$property.Name] = $property.Value }
        }
        if ($plan) {
            if ($plan.Version) {
                $record.version = $plan.Version
                if ($plan.PSObject.Properties["Ref"] -and $plan.Ref) {
                    $record.ref = $plan.Ref
                    # Pinned by commit (tags can move) and, for mirrors, by content hash.
                    if ($plan.PSObject.Properties["Commit"] -and $plan.Commit) { $record.commit = $plan.Commit }
                    if ($plan.PSObject.Properties["ContentSha256"] -and $plan.ContentSha256) { $record.contentSha256 = $plan.ContentSha256 }
                    $record.repository = $plan.Repository
                    $record.downloadUrl = "{0}/archive/refs/tags/{1}.zip" -f $plan.Repository, $plan.Ref
                }
            }
            $record.skills = [string[]]@($plan.Skills)
        }
        $lockLines += "    " + (ConvertTo-PlainJson ([pscustomobject]$record | ConvertTo-Json -Compress -Depth 5))
    }
    $lockText = "{{`n  `"schemaVersion`": {0},`n  `"generatedFor`": `"specify {1}`",`n  `"extensions`": [`n{2}`n  ]`n}}`n" -f $lock.schemaVersion, $GeneratedFor, ($lockLines -join ",`n")
    Write-TextFile $lockPath $lockText
}

function Save-CoreSkills($Snapshot) {
    $prerequisites.specifyCli | Add-Member -NotePropertyName coreSkills -NotePropertyValue ([string[]]@($Snapshot.Skills)) -Force
    $prerequisites.specifyCli | Add-Member -NotePropertyName deprecatedCoreSkills -NotePropertyValue ([string[]]@($Snapshot.Deprecated)) -Force
}

function Save-Prerequisites {
    Write-TextFile $prerequisiteLockPath ((ConvertTo-PlainJson ($prerequisites | ConvertTo-Json -Depth 10)) + "`n")
}

function Get-BackupFiles {
    $files = @($lockPath, $prerequisiteLockPath, $bundlePath, $versionPath, (Join-Path $starterRoot "README.md"), (Join-Path $starterRoot "README.vi.md"), (Join-Path $starterRoot "THIRD_PARTY_NOTICES.md"), (Join-Path $starterRoot "vendor/README.md"))
    $docsDir = Join-Path $starterRoot "docs"
    foreach ($filter in @("*.md", "*.docx")) {
        $files += @(Get-ChildItem -LiteralPath $docsDir -Filter $filter -File | ForEach-Object { $_.FullName })
    }
    $files += @(Get-ProfileBundleManifests)
    return @($files | Where-Object { Test-Path -LiteralPath $_ })
}

function Backup-BundleFiles([string[]]$MirrorPaths = @()) {
    $backupDir = Join-Path ([IO.Path]::GetTempPath()) ("speckit-upgrade-backup/" + (Get-Date -Format "yyyyMMdd-HHmmss") + "-" + [guid]::NewGuid().ToString("N").Substring(0, 8))
    $rootPrefix = [IO.Path]::GetFullPath($starterRoot).TrimEnd('\', '/') + [IO.Path]::DirectorySeparatorChar
    foreach ($file in Get-BackupFiles) {
        $relative = [IO.Path]::GetFullPath($file).Substring($rootPrefix.Length)
        $destination = Join-Path $backupDir $relative
        New-Item -ItemType Directory -Path (Split-Path $destination -Parent) -Force | Out-Null
        Copy-Item -LiteralPath $file -Destination $destination -Force
    }
    # Mirror directories are replaced wholesale, so they are restored the same way.
    New-Item -ItemType Directory -Path $backupDir -Force | Out-Null
    foreach ($mirror in $MirrorPaths) {
        $source = Join-Path $starterRoot $mirror
        if (Test-Path -LiteralPath $source) {
            $destination = Join-Path (Join-Path $backupDir ".mirrors") $mirror
            New-Item -ItemType Directory -Path (Split-Path $destination -Parent) -Force | Out-Null
            Copy-Item -LiteralPath $source -Destination $destination -Recurse -Force
        }
    }
    [IO.File]::WriteAllLines((Join-Path $backupDir ".mirror-list"), [string[]]@($MirrorPaths))
    return $backupDir
}

function Restore-BundleFiles([string]$BackupDir) {
    $backupPrefix = [IO.Path]::GetFullPath($BackupDir).TrimEnd('\', '/') + [IO.Path]::DirectorySeparatorChar
    $mirrorBackup = Join-Path $BackupDir ".mirrors"
    $mirrorList = Join-Path $BackupDir ".mirror-list"
    if (Test-Path -LiteralPath $mirrorList) {
        foreach ($mirror in @([IO.File]::ReadAllLines($mirrorList) | Where-Object { $_ })) {
            Remove-Tree (Join-Path $starterRoot $mirror)
            $saved = Join-Path $mirrorBackup $mirror
            if (Test-Path -LiteralPath $saved) {
                Copy-Item -LiteralPath $saved -Destination (Join-Path $starterRoot $mirror) -Recurse -Force
            }
        }
    }
    foreach ($file in Get-ChildItem -LiteralPath $BackupDir -Recurse -File) {
        if ($file.FullName.StartsWith($mirrorBackup, [StringComparison]::OrdinalIgnoreCase) -or $file.FullName -eq $mirrorList) { continue }
        $destination = Join-Path $starterRoot $file.FullName.Substring($backupPrefix.Length)
        New-Item -ItemType Directory -Path (Split-Path $destination -Parent) -Force | Out-Null
        Copy-Item -LiteralPath $file.FullName -Destination $destination -Force
    }
}

function Get-ProfileBundleManifests {
    $bundlesDir = Join-Path $starterRoot "bundles"
    if (-not (Test-Path -LiteralPath $bundlesDir)) { return @() }
    return @(Get-ChildItem -LiteralPath $bundlesDir -Directory | ForEach-Object { Join-Path $_.FullName "bundle.yml" } | Where-Object { Test-Path -LiteralPath $_ })
}

function Update-BundleManifestText([string]$Text, [hashtable]$ExtensionPins, [hashtable]$WorkflowPins, [string]$BundleVersion, [string]$SpeckitRequirement) {
    $Text = Set-BundleComponentPins $Text "extensions" $ExtensionPins
    $Text = Set-BundleComponentPins $Text "workflows" $WorkflowPins
    if ($BundleVersion) {
        $Text = ([regex]'(?m)^(  version:\s*)["'']?[^"''\r\n]+["'']?').Replace($Text, ('${1}"' + $BundleVersion + '"'), 1)
    }
    if ($SpeckitRequirement) {
        $Text = [regex]::Replace($Text, '(?m)^(  speckit_version:\s*)["'']?[^"''\r\n]+["'']?', ('${1}"' + $SpeckitRequirement + '"'))
    }
    return $Text
}

function Update-DocxVersion([string]$DocxPath, [string]$OldVersion, [string]$NewVersion) {
    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $pattern = '(?<![\d.]){0}(?!\d|\.\d)' -f [regex]::Escape($OldVersion)
    $archive = [IO.Compression.ZipFile]::Open($DocxPath, [IO.Compression.ZipArchiveMode]::Update)
    try {
        $entry = $archive.GetEntry("word/document.xml")
        if (-not $entry) { Write-Warning "$([IO.Path]::GetFileName($DocxPath)) has no word/document.xml."; return }
        $reader = [IO.StreamReader]::new($entry.Open(), [Text.UTF8Encoding]::new($false))
        try { $xml = $reader.ReadToEnd() } finally { $reader.Dispose() }
        if (-not [regex]::IsMatch($xml, $pattern)) {
            Write-Warning "$([IO.Path]::GetFileName($DocxPath)): '$OldVersion' not found in one piece (the text may be split across runs); update it by hand."
            return
        }
        $xml = [regex]::Replace($xml, $pattern, $NewVersion)
        $entry.Delete()
        $newEntry = $archive.CreateEntry("word/document.xml", [IO.Compression.CompressionLevel]::Optimal)
        $writer = [IO.StreamWriter]::new($newEntry.Open(), [Text.UTF8Encoding]::new($false))
        try { $writer.Write($xml) } finally { $writer.Dispose() }
        Write-Step "Updated Spec Kit version in $([IO.Path]::GetFileName($DocxPath))"
    }
    finally {
        $archive.Dispose()
    }
}

function Invoke-BundleValidation {
    if ($SkipValidation) { return }
    Write-Step "Validating bundle"
    & (Join-Path $starterRoot "checks/validate-bundle.ps1") -StarterPath $starterRoot
    if ($LASTEXITCODE -ne 0) { throw "Bundle validation failed. Review the changes above." }
}

if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
    throw "Git is required to query community releases."
}
foreach ($requiredPath in @($lockPath, $prerequisiteLockPath, $bundlePath, $versionPath)) {
    if (-not (Test-Path -LiteralPath $requiredPath)) { throw "Starter manifest is incomplete: $requiredPath" }
}

$lock = Get-Content $lockPath -Raw | ConvertFrom-Json
$prerequisites = Get-Content $prerequisiteLockPath -Raw | ConvertFrom-Json
$lockIds = @($lock.extensions | ForEach-Object { $_.id })
$currentCore = [version]$prerequisites.specifyCli.version

$includeCore = -not $SkipCore
$selectedIds = $lockIds
if ($Only) {
    $requested = @($Only | ForEach-Object { $_ -split "," } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    $unknown = @($requested | Where-Object { $_ -ne "core" -and $_ -notin $lockIds })
    if ($unknown.Count -gt 0) { throw "Unknown extension ID(s) for -Only: $($unknown -join ', ')" }
    $includeCore = $includeCore -and ("core" -in $requested)
    $selectedIds = @($lockIds | Where-Object { $_ -in $requested })
}

if ($RefreshSkills) {
    $backupDir = Backup-BundleFiles
    try {
        $plans = @{}
        $currentCoreSnapshot = $null
        $needsCore = $includeCore -or [bool](@($selectedIds | Where-Object { Test-LockBundled (Get-LockEntry $_) }).Count)
        if ($needsCore) {
            Write-Step "Reading Spec Kit v$currentCore (core skills and bundled extensions)"
            $currentCoreSnapshot = Get-CoreSnapshot "v$currentCore"
            if (-not $currentCoreSnapshot) { throw "Cannot read core command templates of $CoreRepository v$currentCore." }
        }
        foreach ($id in $selectedIds) {
            $entry = Get-LockEntry $id
            if (Test-LockBundled $entry) {
                $snapshot = $currentCoreSnapshot.Extensions[$id]
                if (-not $snapshot) { throw "Spec Kit v$currentCore does not bundle extension '$id'." }
                Write-Step "Reading skills of bundled $id from Spec Kit v$currentCore"
            }
            else {
                $offlineSource = Get-LockOfflineSource $entry
                $localManifest = if ($offlineSource) { Join-Path (Join-Path $starterRoot $offlineSource) "extension.yml" } else { $null }
                if ($localManifest -and (Test-Path -LiteralPath $localManifest)) {
                    # Mirrors are pristine snapshots of the pinned tag and vendored
                    # copies are what actually gets installed: no network needed.
                    Write-Step "Reading skills of $id from $offlineSource"
                    $snapshot = Read-ExtensionManifest $localManifest
                }
                else {
                    Write-Step "Reading skills of $id $($entry.ref)"
                    $snapshot = Get-ExtensionSnapshot $id $entry.repository $entry.ref
                }
                if (-not $snapshot) { throw "Cannot read extension.yml of $id at $($entry.ref)." }
            }
            if ($snapshot.Version -ne $entry.version) { Write-Warning "$id declares version $($snapshot.Version), lock says $($entry.version)." }
            $plans[$id] = [pscustomobject]@{ Version = $null; Skills = $snapshot.Skills }
        }
        Save-ExtensionLock $prerequisites.specifyCli.version $plans
        if ($includeCore) {
            Save-CoreSkills $currentCoreSnapshot
            Save-Prerequisites
        }
        Write-Host "Skill lists refreshed for $($plans.Count) extension(s)$(if ($includeCore) { ' and core' })." -ForegroundColor Green
        Invoke-BundleValidation
    }
    catch {
        Restore-BundleFiles $backupDir
        Write-Warning "Refresh failed; bundle files restored from $backupDir"
        throw
    }
    Write-Host "Backup: $backupDir" -ForegroundColor DarkGray
    return
}

$coreSkills = @($prerequisites.specifyCli.coreSkills)
$deprecatedCoreSkills = @($prerequisites.specifyCli.deprecatedCoreSkills)
if ($coreSkills.Count -eq 0) {
    Write-Step "Core skill list missing from prerequisites.lock.json; reading Spec Kit v$currentCore"
    $currentCoreSnapshot = Get-CoreSnapshot "v$currentCore"
    if (-not $currentCoreSnapshot) { throw "Cannot read core skills of Spec Kit v$currentCore. Run -RefreshSkills when online." }
    $coreSkills = @($currentCoreSnapshot.Skills)
    $deprecatedCoreSkills = @($currentCoreSnapshot.Deprecated)
}
$skillReferences = Get-BundleSkillReferences

$results = @()
$targetCore = $currentCore
$coreSnapshot = $null
$coreChanges = $false
$plannedExtensions = @{}
$bundledPlans = @{}
if ($includeCore) {
    Write-Step "Checking Spec Kit CLI releases at $CoreRepository"
    $latestCore = Get-LatestTag $CoreRepository
    $notes = @()
    if (-not $latestCore) {
        $status = "error"
        $latestText = "?"
        $notes += "cannot list tags of $CoreRepository"
    }
    elseif ($latestCore.Version -le $currentCore) {
        $status = "up-to-date"
        $latestText = "$($latestCore.Version)"
        $referencedDeprecated = @($skillReferences | Where-Object { $_.Skill -in $deprecatedCoreSkills })
        foreach ($group in ($referencedDeprecated | Group-Object Skill)) {
            $notes += "deprecated $($group.Name) still used at $(@($group.Group | ForEach-Object { $_.Location }) -join ', ')"
        }
    }
    else {
        $latestText = "$($latestCore.Version)"
        $coreSnapshot = Get-CoreSnapshot $latestCore.Ref
        if (-not $coreSnapshot) {
            $status = "error"
            $notes += "cannot read core command templates at $($latestCore.Ref)"
        }
        else {
            $impact = Get-SkillImpact "core" $coreSkills $coreSnapshot.Skills
            $coreBreaking = $impact.Breaking
            $notes += $impact.Notes
            # Bundled extensions ship inside the CLI, so they move with the core pin.
            foreach ($bundledEntry in @($lock.extensions | Where-Object { Test-LockBundled $_ })) {
                $bundledSnapshot = $coreSnapshot.Extensions[$bundledEntry.id]
                if (-not $bundledSnapshot) {
                    $coreBreaking = $true
                    $notes += "drops bundled extension $($bundledEntry.id), still pinned in extensions.lock.json"
                    continue
                }
                $bundledImpact = Get-SkillImpact $bundledEntry.id @($bundledEntry.skills) $bundledSnapshot.Skills
                if ($bundledImpact.Breaking) { $coreBreaking = $true }
                $notes += $bundledImpact.Notes
                if ($bundledSnapshot.Version -ne $bundledEntry.version) { $notes += "bundled $($bundledEntry.id) $($bundledEntry.version) -> $($bundledSnapshot.Version)" }
                $bundledPlans[$bundledEntry.id] = [pscustomobject]@{ Version = $bundledSnapshot.Version; Skills = $bundledSnapshot.Skills }
            }
            $coreIsMajor = Test-MajorChange $currentCore $latestCore.Version
            $status = if ($coreBreaking) { "breaking" } elseif ($coreIsMajor) { "major" } else { "upgrade" }
            if ($coreIsMajor) { $notes += "major release; read $CoreRepository/blob/$($latestCore.Ref)/CHANGELOG.md" }
            $referencedDeprecated = @($skillReferences | Where-Object { $_.Skill -in $coreSnapshot.Deprecated })
            foreach ($group in ($referencedDeprecated | Group-Object Skill)) {
                $notes += "deprecated $($group.Name) still used at $(@($group.Group | ForEach-Object { $_.Location }) -join ', ')"
            }
            if (Test-UpgradeApplicable $status $coreIsMajor) {
                $coreChanges = $true
                $targetCore = $latestCore.Version
                foreach ($bundledId in $bundledPlans.Keys) { $plannedExtensions[$bundledId] = $bundledPlans[$bundledId] }
            }
        }
    }
    $results += [pscustomobject]@{ Component = "core"; Current = "$currentCore"; Latest = $latestText; Status = $status; Notes = $notes }
}

$catalog = $null
if (@($selectedIds | Where-Object { -not (Test-LockBundled (Get-LockEntry $_)) }).Count -gt 0) {
    Write-Step "Loading community catalog"
    $catalog = Get-CommunityCatalog
}

foreach ($id in $selectedIds) {
    $entry = Get-LockEntry $id
    if (Test-LockBundled $entry) {
        $latestBundled = if ($bundledPlans.ContainsKey($id)) { $bundledPlans[$id].Version } else { "-" }
        $results += [pscustomobject]@{ Component = $id; Current = $entry.version; Latest = $latestBundled; Status = "bundled"; Notes = @() }
        continue
    }
    if ($entry.PSObject.Properties["source"] -and $entry.source) {
        # Patched copies are upgraded by hand, but a newer upstream release is still worth knowing about.
        Write-Step "Checking $id (vendored)"
        $vendoredNotes = @("patched copy in $($entry.source); upgrade manually")
        $latestUpstream = Get-LatestTag $entry.repository
        $pinnedUpstream = ConvertTo-SemVer $entry.ref
        if ($latestUpstream -and $pinnedUpstream -and $latestUpstream.Version -gt $pinnedUpstream) {
            $vendoredNotes += "upstream released $($latestUpstream.Ref); re-vendor, re-apply the patch from vendor/README.md and re-test"
        }
        $latestVendored = if ($latestUpstream) { "$($latestUpstream.Version)" } else { "?" }
        $results += [pscustomobject]@{ Component = $id; Current = $entry.version; Latest = $latestVendored; Status = "vendored"; Notes = $vendoredNotes }
        continue
    }
    $currentVersion = ConvertTo-SemVer $entry.ref
    if (-not $currentVersion) { $currentVersion = ConvertTo-SemVer $entry.version }
    $repository = $entry.repository
    $notes = @()

    $catalogEntry = $null
    if ($catalog -and $catalog.PSObject.Properties[$id]) { $catalogEntry = $catalog.$id }
    if ($catalogEntry -and $catalogEntry.repository -and $catalogEntry.repository.TrimEnd('/') -ne $repository.TrimEnd('/')) {
        # The catalog is fetched from a branch: a changed entry must never re-point the pin by
        # itself (it could name someone else's fork). Review the new repository, then opt in.
        if ($AcceptRepositoryMove -contains $id) {
            $notes += "repository moved to $($catalogEntry.repository) (accepted)"
            $repository = $catalogEntry.repository.TrimEnd('/')
        }
        else {
            $notes += "catalog lists another repository, $($catalogEntry.repository); kept the pinned one (review it, then rerun with -AcceptRepositoryMove $id)"
        }
    }

    Write-Step "Checking $id"
    $latest = Get-LatestTag $repository
    if (-not $latest -and $repository -ne $entry.repository) {
        $notes += "new repository unreachable; using pinned repository"
        $repository = $entry.repository
        $latest = Get-LatestTag $repository
    }
    if (-not $latest) {
        $results += [pscustomobject]@{ Component = $id; Current = $entry.version; Latest = "?"; Status = "error"; Notes = @("cannot list release tags of $repository") }
        continue
    }
    if ($catalogEntry -and $catalogEntry.version) {
        $catalogVersion = ConvertTo-SemVer $catalogEntry.version
        if ($catalogVersion -and $catalogVersion -lt $latest.Version) { $notes += "catalog still lists $($catalogEntry.version)" }
    }
    if ($latest.Version -le $currentVersion) {
        $results += [pscustomobject]@{ Component = $id; Current = $entry.version; Latest = "$($latest.Version)"; Status = "up-to-date"; Notes = $notes }
        continue
    }

    $snapshot = Get-ExtensionSnapshot $id $repository $latest.Ref
    if (-not $snapshot -or -not $snapshot.Version) {
        $results += [pscustomobject]@{ Component = $id; Current = $entry.version; Latest = "$($latest.Version)"; Status = "error"; Notes = @("tag $($latest.Ref) has no readable extension.yml") }
        continue
    }
    if ($snapshot.Version -ne "$($latest.Version)") { $notes += "manifest declares $($snapshot.Version) at tag $($latest.Ref)" }

    $oldSkills = @($entry.skills)
    if ($null -eq $entry.skills) {
        $currentSnapshot = Get-ExtensionSnapshot $id $entry.repository $entry.ref
        if ($currentSnapshot) { $oldSkills = @($currentSnapshot.Skills) }
    }
    $impact = Get-SkillImpact $id $oldSkills $snapshot.Skills
    $notes += $impact.Notes
    $isMajor = Test-MajorChange $currentVersion $latest.Version
    $status = if ($impact.Breaking) { "breaking" } elseif ($isMajor) { "major" } else { "upgrade" }
    if ($isMajor) { $notes += "major release $currentVersion -> $($latest.Version)" }

    $requiredCore = Get-MinimumRequirement $snapshot.Requirement
    if ($requiredCore -and $requiredCore -gt $targetCore) {
        $status = "blocked"
        $notes += "requires Spec Kit $($snapshot.Requirement); bundle pins $targetCore"
    }
    if ($entry.hold) {
        $status = "held"
        $notes = @("hold: $($entry.hold.reason)") + $notes
    }
    if ($catalogEntry -and $catalogEntry.changelog) { $notes += "changelog: $($catalogEntry.changelog)" }

    $results += [pscustomobject]@{ Component = $id; Current = $entry.version; Latest = $snapshot.Version; Status = $status; Notes = $notes }
    if (Test-UpgradeApplicable $status $isMajor) {
        $plannedExtensions[$id] = [pscustomobject]@{ Version = $snapshot.Version; Ref = $latest.Ref; Repository = $repository; Skills = $snapshot.Skills }
    }
}

Write-Host ""
$results | Format-Table -AutoSize Component, Current, Latest, Status | Out-String -Width 200 | Write-Host
foreach ($result in ($results | Where-Object { @($_.Notes).Count -gt 0 })) {
    Write-Host ("{0} [{1}]" -f $result.Component, $result.Status) -ForegroundColor Yellow
    foreach ($note in $result.Notes) { Write-Host "  - $note" }
}
$notApplied = @($results | Where-Object {
    $_.Status -notin @("up-to-date", "bundled") -and -not ($_.Component -eq "core" -and $coreChanges) -and -not $plannedExtensions.ContainsKey($_.Component)
})
if ($notApplied.Count -gt 0) {
    Write-Host ""
    Write-Warning ("Not applied: {0}." -f (($notApplied | ForEach-Object { "$($_.Component) [$($_.Status)]" }) -join ", "))
}
if (-not $coreChanges -and $plannedExtensions.Count -eq 0) {
    Write-Host "No applicable upgrades." -ForegroundColor Green
    return
}
if (-not $Apply) {
    Write-Host ""
    Write-Host ("Applicable: {0}. Re-run with -Apply to write the new pins." -f ((@($(if ($coreChanges) { "core" })) + @($plannedExtensions.Keys | Sort-Object) | Where-Object { $_ }) -join ", ")) -ForegroundColor Yellow
    return
}

$oldCore = "$currentCore"
$newCore = "$targetCore"
$currentBundleVersion = [version](Get-Content $versionPath -Raw).Trim()
if (-not $BundleVersion) {
    # docs/MAINTAINER.md: a changed CLI requirement is a major bump.
    if ($coreChanges) { $BundleVersion = "{0}.0.0" -f ($currentBundleVersion.Major + 1) }
    else { $BundleVersion = "{0}.{1}.0" -f $currentBundleVersion.Major, ($currentBundleVersion.Minor + 1) }
}
if (-not (ConvertTo-SemVer $BundleVersion)) { throw "-BundleVersion must be MAJOR.MINOR.PATCH: $BundleVersion" }

# Community extensions are installed offline from vendor/mirror snapshots, so a
# new pin also needs a new snapshot of its tag.
$mirrorUpdates = @()
foreach ($id in ($plannedExtensions.Keys | Sort-Object)) {
    $entry = Get-LockEntry $id
    $plan = $plannedExtensions[$id]
    # Online-only pins are never mirrored (not redistributable); installers clone their tag.
    if ((Test-LockBundled $entry) -or (Test-LockOnlineOnly $entry) -or ($entry.PSObject.Properties["source"] -and $entry.source) -or -not $plan.PSObject.Properties["Ref"]) { continue }
    $mirrorPath = if ($entry.PSObject.Properties["mirror"] -and $entry.mirror) { [string]$entry.mirror } else { "vendor/mirror/extensions/$id" }
    if (-not ($entry.PSObject.Properties["mirror"] -and $entry.mirror)) { $plan | Add-Member -NotePropertyName Mirror -NotePropertyValue $mirrorPath -Force }
    $mirrorUpdates += [pscustomobject]@{ Id = $id; Path = $mirrorPath; Plan = $plan }
}

$backupDir = Backup-BundleFiles -MirrorPaths @($mirrorUpdates | ForEach-Object { $_.Path })
# 'finally' (not only 'catch') so Ctrl+C or a terminating error also restores the backup.
$upgradeCompleted = $false
try {
    # Mirrors first: the lock records the commit and content hash of each new snapshot.
    foreach ($update in $mirrorUpdates) {
        $snapshot = Update-ExtensionMirror $update.Id $update.Plan.Repository $update.Plan.Ref $update.Path $update.Plan.Version
        $update.Plan | Add-Member -NotePropertyName Commit -NotePropertyValue $snapshot.Commit -Force
        $update.Plan | Add-Member -NotePropertyName ContentSha256 -NotePropertyValue $snapshot.ContentSha256 -Force
    }
    # Pins that are not mirrored (online-only) still record the commit their tag points to today.
    foreach ($id in $plannedExtensions.Keys) {
        $plan = $plannedExtensions[$id]
        if (-not ($plan.PSObject.Properties["Ref"] -and $plan.Ref) -or ($plan.PSObject.Properties["Commit"] -and $plan.Commit)) { continue }
        $remote = @(Get-NativeOutput "git" @("ls-remote", $plan.Repository, "refs/tags/$($plan.Ref)", "refs/tags/$($plan.Ref)^{}")) -join "`n"
        $peeled = [regex]::Match($remote, '(?m)^([0-9a-f]{40})\s+refs/tags/' + [regex]::Escape($plan.Ref) + '\^\{\}')
        $direct = [regex]::Match($remote, '(?m)^([0-9a-f]{40})\s+refs/tags/' + [regex]::Escape($plan.Ref) + '\s*$')
        $commit = if ($peeled.Success) { $peeled.Groups[1].Value } elseif ($direct.Success) { $direct.Groups[1].Value } else { $null }
        if (-not $commit) { throw "Cannot resolve the commit of $($plan.Repository) tag $($plan.Ref)." }
        $plan | Add-Member -NotePropertyName Commit -NotePropertyValue $commit -Force
    }
    Write-Step "Writing extensions.lock.json"
    Save-ExtensionLock $newCore $plannedExtensions

    $extensionPins = @{}
    foreach ($id in $plannedExtensions.Keys) { $extensionPins[$id] = $plannedExtensions[$id].Version }
    # Workflows packaged inside the CLI (bugfix, assess): profile bundles pin their exact versions,
    # so a CLI bump must re-pin them too. Only IDs present in provides.workflows are rewritten.
    $workflowPins = @{}
    if ($coreChanges -and $coreSnapshot -and $coreSnapshot.Workflows) {
        foreach ($workflowId in $coreSnapshot.Workflows.Keys) { $workflowPins[[string]$workflowId] = [string]$coreSnapshot.Workflows[$workflowId] }
    }
    $speckitRequirement = $null

    if ($coreChanges) {
        Write-Step "Pinning Spec Kit CLI $newCore (was $oldCore)"
        $prerequisites.specifyCli.version = $newCore
        $prerequisites.specifyCli.minimumVersion = $newCore
        Save-CoreSkills $coreSnapshot
        Save-Prerequisites
        $speckitRequirement = ">=$newCore"

        # A version may end a sentence ("1.2.3."), but must not be part of a longer one ("1.2.30", "1.2.3.4").
        $oldCorePattern = '(?<![\d.]){0}(?!\d|\.\d)' -f [regex]::Escape($oldCore)
        # vendor/README.md is left alone: it records which CLI release rejected upstream manifests (history, not a pin).
        foreach ($document in @(Get-Item (Join-Path $starterRoot "README.md")) + @(Get-Item (Join-Path $starterRoot "README.vi.md") -ErrorAction SilentlyContinue) + @(Get-Item (Join-Path $starterRoot "THIRD_PARTY_NOTICES.md") -ErrorAction SilentlyContinue) + @(Get-ChildItem (Join-Path $starterRoot "docs") -Filter "*.md")) {
            $documentText = [IO.File]::ReadAllText($document.FullName)
            if ([regex]::IsMatch($documentText, $oldCorePattern)) {
                Write-TextFile $document.FullName ([regex]::Replace($documentText, $oldCorePattern, $newCore))
                Write-Step "Updated Spec Kit version in $($document.Name)"
            }
        }
        foreach ($docx in Get-ChildItem (Join-Path $starterRoot "docs") -Filter "*.docx" -File) {
            Update-DocxVersion $docx.FullName $oldCore $newCore
        }
    }

    Write-Step "Writing bundle manifests and VERSION $BundleVersion"
    foreach ($manifest in @($bundlePath) + @(Get-ProfileBundleManifests)) {
        $manifestText = [IO.File]::ReadAllText($manifest)
        Write-TextFile $manifest (Update-BundleManifestText -Text $manifestText -ExtensionPins $extensionPins -WorkflowPins $workflowPins -BundleVersion $BundleVersion -SpeckitRequirement $speckitRequirement)
    }
    Write-TextFile $versionPath $BundleVersion

    Write-Host ""
    Write-Host "Release notes draft (bundle $BundleVersion):" -ForegroundColor Green
    if ($coreChanges) { Write-Host "- Spec Kit CLI: $oldCore -> $newCore" }
    foreach ($id in ($plannedExtensions.Keys | Sort-Object)) {
        $previous = ($results | Where-Object { $_.Component -eq $id }).Current
        Write-Host ("- {0}: {1} -> {2}" -f $id, $previous, $plannedExtensions[$id].Version)
    }
    $pendingWiring = @($results | Where-Object { ($_.Component -eq "core" -and $coreChanges) -or $plannedExtensions.ContainsKey($_.Component) } |
        ForEach-Object { $_.Notes } | Where-Object { $_ -like "drops *" -or $_ -like "new skills *" -or $_ -like "deprecated *" })
    if ($pendingWiring.Count -gt 0) {
        Write-Host ""
        Write-Host "Agents/flows/harness follow-up:" -ForegroundColor Yellow
        $pendingWiring | ForEach-Object { Write-Host "  - $_" }
    }

    Invoke-BundleValidation
    $upgradeCompleted = $true
}
finally {
    if (-not $upgradeCompleted) {
        # Report a failed restore without hiding the error that triggered it.
        try {
            Restore-BundleFiles $backupDir
            Write-Warning "Upgrade failed; bundle files restored from $backupDir"
        }
        catch {
            Write-Warning "Upgrade failed AND restoring from $backupDir failed: $($_.Exception.Message). Restore the files from that folder by hand."
        }
    }
}
Write-Host "Backup: $backupDir" -ForegroundColor DarkGray
Write-Host ""
Write-Host "Next: when the CLI or uv changed, rebuild the offline payloads with -RefreshRequirements / --refresh-requirements (review the requirements/ diff; never -PackageOnly), install the bundle into a sandbox project with .\install.ps1 -Force, run checks\validate-install.ps1 on it, then follow docs/MAINTAINER.md." -ForegroundColor Yellow
