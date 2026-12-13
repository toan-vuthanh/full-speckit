# Shared helpers for reading Spec Kit extension manifests (extension.yml) without
# a YAML parser. Dot-source this file; it defines functions only.
#
# Skill names follow the Spec Kit CLI rules (src/specify_cli/extensions):
#   - a primary command must match speckit.<extension>.<command>; a two-part name
#     whose first part is "speckit" or the extension ID is auto-corrected to
#     speckit.<extension>.<command> (speckit.tinyspec -> speckit.tinyspec.tinyspec);
#   - aliases are free-form; some integrations render them as extra skills, so
#     they are reported separately (AliasSkills) and never relied upon;
#   - skill name = "speckit-" + name without the "speckit." prefix, "." -> "-".

# Extensions that ship commands under a legacy prefix; install.ps1/install.sh
# rewrite them to speckit.<id>. before installation.
$script:FullSpeckitLegacyCommandPrefixes = @{ "pr-bridge" = "speckit.pr."; "ci-guard" = "speckit.ci." }

function Get-LegacyCommandPrefix([string]$ExtensionId) {
    return $script:FullSpeckitLegacyCommandPrefixes[$ExtensionId]
}

function ConvertTo-CanonicalCommandName([string]$Name, [string]$ExtensionId) {
    $legacyPrefix = Get-LegacyCommandPrefix $ExtensionId
    if ($legacyPrefix -and $Name.StartsWith($legacyPrefix)) {
        $Name = "speckit.$ExtensionId." + $Name.Substring($legacyPrefix.Length)
    }
    if ($Name -cmatch '^speckit\.[a-z0-9-]+\.[a-z0-9-]+$') { return $Name }
    $parts = $Name.Split('.')
    if ($parts.Count -eq 2 -and ($parts[0] -eq "speckit" -or $parts[0] -eq $ExtensionId)) {
        return "speckit.$ExtensionId.$($parts[1])"
    }
    return $Name
}

function ConvertTo-SkillName([string]$CommandName) {
    $short = $CommandName
    if ($short.StartsWith("speckit.")) { $short = $short.Substring("speckit.".Length) }
    return "speckit-" + $short.Replace(".", "-")
}

function ConvertFrom-YamlScalar([string]$Value) {
    $text = $Value.Trim()
    if ($text -match '^"(.*)"\s*(#.*)?$') { return $Matches[1] }
    if ($text -match "^'(.*)'\s*(#.*)?$") { return $Matches[1] }
    return ($text -replace '\s+#.*$', '').Trim()
}

function Read-ExtensionManifest([string]$Path) {
    <#
    Returns Id, Version, Requirement, Name, Description, Author, License, Commands
    (canonical names), Aliases, Skills and AliasSkills (sorted, unique) for an
    extension.yml, or $null when the file is missing.
    #>
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    $section = $null
    $inCommands = $false
    $aliasIndent = -1
    $id = $null; $version = $null; $requirement = $null
    $metadata = @{}
    $rawCommands = @(); $aliases = @()
    foreach ($line in [IO.File]::ReadAllLines($Path)) {
        if ($line -match '^\s*(#.*)?$') { continue }
        $indent = $line.Length - $line.TrimStart().Length
        if ($indent -eq 0) {
            $section = if ($line -match '^([A-Za-z_][\w-]*):') { $Matches[1] } else { $null }
            $inCommands = $false
            $aliasIndent = -1
            continue
        }
        if ($aliasIndent -ge 0) {
            if ($indent -gt $aliasIndent -and $line -match '^\s*-\s+(.+)$') {
                $aliases += ConvertFrom-YamlScalar $Matches[1]
                continue
            }
            $aliasIndent = -1
        }
        switch ($section) {
            "extension" {
                if (-not $id -and $line -match '^\s+id:\s*(.+)$') { $id = ConvertFrom-YamlScalar $Matches[1] }
                elseif (-not $version -and $line -match '^\s+version:\s*(.+)$') { $version = ConvertFrom-YamlScalar $Matches[1] }
                elseif ($line -match '^\s+(name|description|author|license):\s*(.+)$' -and -not $metadata.ContainsKey($Matches[1])) {
                    $metadata[$Matches[1]] = ConvertFrom-YamlScalar $Matches[2]
                }
            }
            "requires" {
                if (-not $requirement -and $line -match '^\s+speckit_version:\s*(.+)$') { $requirement = ConvertFrom-YamlScalar $Matches[1] }
            }
            "provides" {
                if ($indent -le 2 -and $line -match '^\s+([A-Za-z_][\w-]*):') {
                    $inCommands = ($Matches[1] -eq "commands")
                    continue
                }
                if (-not $inCommands) { continue }
                if ($line -match '^\s*-\s*name:\s*(.+)$') { $rawCommands += ConvertFrom-YamlScalar $Matches[1] }
                elseif ($line -match '^\s*aliases:\s*\[(.*)\]\s*(#.*)?$') {
                    foreach ($item in ($Matches[1] -split ',')) {
                        $alias = ConvertFrom-YamlScalar $item
                        if ($alias) { $aliases += $alias }
                    }
                }
                elseif ($line -match '^(\s*)aliases:\s*$') { $aliasIndent = $Matches[1].Length }
            }
        }
    }
    $commands = @($rawCommands | ForEach-Object { ConvertTo-CanonicalCommandName $_ $id })
    # Aliases become skills only for some integrations (Claude, Codex; not Copilot),
    # so agents and checks rely on primary command skills alone.
    $skills = @($commands | Where-Object { $_ } | ForEach-Object { ConvertTo-SkillName $_ } | Sort-Object -Unique)
    $aliasSkills = @($aliases | Where-Object { $_ } | ForEach-Object { ConvertTo-SkillName $_ } | Sort-Object -Unique)
    return [pscustomobject]@{
        Id = $id
        Version = $version
        Requirement = $requirement
        Name = $metadata["name"]
        Description = $metadata["description"]
        Author = $metadata["author"]
        License = $metadata["license"]
        Commands = [string[]]$commands
        Aliases = [string[]]$aliases
        Skills = [string[]]$skills
        AliasSkills = [string[]]$aliasSkills
    }
}

function Read-BundleManifest([string]$Path) {
    <#
    Reads a bundle.yml written in the layout used by this starter:
    bundle metadata, requires.speckit_version and provides.<kind> lists of
    "- id:" items with version/priority/strategy. Components are returned per
    kind because an extension and a workflow may share an ID (bugfix).
    #>
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    $section = $null; $kind = $null; $current = $null
    $bundle = @{}; $requirement = $null
    $components = @{ extensions = @(); presets = @(); workflows = @(); steps = @(); bundles = @() }
    foreach ($line in [IO.File]::ReadAllLines($Path)) {
        if ($line -match '^\s*(#.*)?$') { continue }
        $indent = $line.Length - $line.TrimStart().Length
        if ($indent -eq 0) {
            $section = if ($line -match '^([A-Za-z_][\w-]*):') { $Matches[1] } else { $null }
            $kind = $null; $current = $null
            continue
        }
        if ($section -eq "bundle" -and $line -match '^\s{2}([a-z_]+):\s*(.+)$') { $bundle[$Matches[1]] = ConvertFrom-YamlScalar $Matches[2] }
        elseif ($section -eq "requires" -and $line -match '^\s{2}speckit_version:\s*(.+)$') { $requirement = ConvertFrom-YamlScalar $Matches[1] }
        elseif ($section -eq "provides") {
            if ($indent -eq 2 -and $line -match '^\s{2}([a-z]+):') { $kind = $Matches[1]; $current = $null; continue }
            if (-not $kind -or -not $components.ContainsKey($kind)) { continue }
            if ($line -match '^\s*-\s*id:\s*(.+)$') {
                $current = [ordered]@{ Id = ConvertFrom-YamlScalar $Matches[1]; Version = $null; Priority = $null; Strategy = $null }
                $components[$kind] += [pscustomobject]$current
                $current = $components[$kind][-1]
            }
            elseif ($current -and $line -match '^\s+(version|priority|strategy):\s*(.+)$') {
                $field = (Get-Culture).TextInfo.ToTitleCase($Matches[1])
                $current.$field = ConvertFrom-YamlScalar $Matches[2]
            }
        }
    }
    return [pscustomobject]@{
        Id = $bundle["id"]
        Name = $bundle["name"]
        Version = $bundle["version"]
        Role = $bundle["role"]
        Description = $bundle["description"]
        Author = $bundle["author"]
        License = $bundle["license"]
        SpeckitRequirement = $requirement
        Extensions = @($components.extensions)
        Presets = @($components.presets)
        Workflows = @($components.workflows)
    }
}

function Set-BundleComponentPins([string]$Text, [string]$Kind, [hashtable]$Pins) {
    <#
    Rewrites "version:" of the listed component IDs inside provides.<Kind> only,
    so an extension pin never leaks into a workflow with the same ID.
    #>
    if (-not $Pins -or $Pins.Count -eq 0) { return $Text }
    $newline = if ($Text.Contains("`r`n")) { "`r`n" } else { "`n" }
    $lines = $Text -split '\r?\n'
    $section = $null; $kind = $null; $currentId = $null
    for ($index = 0; $index -lt $lines.Count; $index++) {
        $line = $lines[$index]
        if ($line -match '^\s*(#.*)?$') { continue }
        $indent = $line.Length - $line.TrimStart().Length
        if ($indent -eq 0) {
            $section = if ($line -match '^([A-Za-z_][\w-]*):') { $Matches[1] } else { $null }
            $kind = $null; $currentId = $null
            continue
        }
        if ($section -ne "provides") { continue }
        if ($indent -eq 2 -and $line -match '^\s{2}([a-z]+):') { $kind = $Matches[1]; $currentId = $null; continue }
        if ($kind -ne $Kind) { continue }
        if ($line -match '^\s*-\s*id:\s*(.+)$') { $currentId = ConvertFrom-YamlScalar $Matches[1]; continue }
        if ($currentId -and $Pins.ContainsKey($currentId) -and $line -match '^(\s+version:\s*)') {
            $lines[$index] = $Matches[1] + '"' + $Pins[$currentId] + '"'
        }
    }
    return ($lines -join $newline)
}

function Read-WorkflowManifest([string]$Path) {
    # Returns Id, Version, SpeckitRequirement and the Spec Kit commands a workflow.yml dispatches.
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    $section = $null; $id = $null; $version = $null; $requirement = $null; $commands = @()
    foreach ($line in [IO.File]::ReadAllLines($Path)) {
        if ($line -match '^\s*(#.*)?$') { continue }
        if ($line -match '^([A-Za-z_][\w-]*):') { $section = $Matches[1]; continue }
        if ($section -eq "workflow" -and -not $id -and $line -match '^\s{2}id:\s*(.+)$') { $id = ConvertFrom-YamlScalar $Matches[1] }
        elseif ($section -eq "workflow" -and -not $version -and $line -match '^\s{2}version:\s*(.+)$') { $version = ConvertFrom-YamlScalar $Matches[1] }
        elseif ($section -eq "requires" -and $line -match '^\s{2}speckit_version:\s*(.+)$') { $requirement = ConvertFrom-YamlScalar $Matches[1] }
        elseif ($section -eq "steps" -and $line -match '^\s*(-\s*)?command:\s*(.+)$') { $commands += ConvertFrom-YamlScalar $Matches[2] }
    }
    return [pscustomobject]@{ Id = $id; Version = $version; SpeckitRequirement = $requirement; Commands = [string[]]@($commands | Sort-Object -Unique) }
}

function Get-LockOfflineSource($Entry) {
    <#
    Returns the bundle-relative directory an extension installs from offline:
    the patched 'source' copy, else the pristine 'mirror' snapshot, else $null.
    #>
    if ($Entry.PSObject.Properties["source"] -and $Entry.source) { return [string]$Entry.source }
    if ($Entry.PSObject.Properties["mirror"] -and $Entry.mirror) { return [string]$Entry.mirror }
    return $null
}

function Test-LockOnlineOnly($Entry) {
    # Not redistributed in this bundle (e.g. no upstream license text): installed from its Git tag only.
    return [bool]($Entry.PSObject.Properties["onlineOnly"] -and $Entry.onlineOnly)
}

function Test-LockBundled($Entry) {
    # Bundled extensions ship inside the Spec Kit CLI and install without a directory.
    return [bool]($Entry.PSObject.Properties["bundled"] -and $Entry.bundled)
}

function Get-TreeSha256([string]$Path) {
    <#
    Content hash of an extension folder (contentSha256 in extensions.lock.json); same rule as
    lib/tree_hash.py: .git/__pycache__ folders and .DS_Store files are skipped, CRLF is read as
    LF, and "<file sha256>  <relative path>`n" lines sorted by ordinal path are hashed.
    #>
    $rootFull = [IO.Path]::GetFullPath($Path).TrimEnd('\', '/')
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        $entries = @{}
        foreach ($file in Get-ChildItem -LiteralPath $rootFull -Recurse -File -Force) {
            $relative = $file.FullName.Substring($rootFull.Length + 1).Replace('\', '/')
            $segments = $relative.Split('/')
            if ($file.Name -eq ".DS_Store" -or ($segments | Select-Object -SkipLast 1 | Where-Object { $_ -eq ".git" -or $_ -eq "__pycache__" })) { continue }
            $bytes = [IO.File]::ReadAllBytes($file.FullName)
            $normalized = New-Object IO.MemoryStream ($bytes.Length)
            $start = 0
            $index = [Array]::IndexOf($bytes, [byte]13, 0)
            while ($index -ge 0 -and $index -lt $bytes.Length - 1) {
                if ($bytes[$index + 1] -eq 10) {
                    $normalized.Write($bytes, $start, $index - $start)
                    $start = $index + 1
                }
                $index = [Array]::IndexOf($bytes, [byte]13, $index + 1)
            }
            $normalized.Write($bytes, $start, $bytes.Length - $start)
            $entries[$relative] = ([BitConverter]::ToString($sha.ComputeHash($normalized.ToArray())) -replace '-', '').ToLowerInvariant()
        }
        $keys = [string[]]@($entries.Keys)
        [Array]::Sort($keys, [StringComparer]::Ordinal)
        $manifest = New-Object Text.StringBuilder
        foreach ($key in $keys) { [void]$manifest.Append($entries[$key]).Append("  ").Append($key).Append("`n") }
        return ([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($manifest.ToString()))) -replace '-', '').ToLowerInvariant()
    }
    finally { $sha.Dispose() }
}

function Assert-LockContent($Entry, [string]$Folder) {
    # Throws when a vendored/mirrored extension folder differs from contentSha256 in the lock.
    if (-not ($Entry.PSObject.Properties["contentSha256"] -and $Entry.contentSha256)) { return }
    $actual = Get-TreeSha256 $Folder
    if ($actual -ne ([string]$Entry.contentSha256).ToLowerInvariant()) {
        throw "Content of $Folder does not match extensions.lock.json for '$($Entry.id)' (expected $($Entry.contentSha256), got $actual). Re-extract the bundle; maintainers: refresh the mirror and the lock with upgrade-bundle.ps1."
    }
}
