[CmdletBinding()]
param(
    [string]$TargetPath = ".",
    [ValidateSet("lean-delivery", "new-project", "brownfield-maintenance", "jira-support", "full-governed")]
    [string]$Profile = "full-governed",
    [ValidateSet("claude", "copilot", "codex")]
    [string]$Integration = "codex",
    [switch]$DryRun,
    [Alias("h")]
    [switch]$Help
)

$ErrorActionPreference = "Stop"

if ($Help) {
    Write-Host @"
Full Speckit Starter - agent and harness installer

Usage:
  .\agents\install-agents.ps1 [-TargetPath <path>] [-Profile <name>] [-Integration <agent>] [-DryRun]

Renders the flow and role agents listed in agents/profiles/<profile>.txt with the
harness (harness/harness.json merged with .specify/harness/overrides.json) into:
  claude   .claude/agents/<name>.md (+ permissions.deny in .claude/settings.json)
  copilot  .github/agents/<name>.agent.md
  codex    .codex/agents/<name>.toml

Python 3.8+ is required: py -3, python3 or python on PATH, otherwise 'uv run'.
Claude Code hooks pick their own interpreter at run time through
.specify/harness/hooks/run-hook.sh.
"@
    return
}

# The renderer is Python so Windows and macOS/Linux share one implementation.
# Each candidate is probed because 'python' may be the Microsoft Store stub.
function Resolve-Python {
    $candidates = @(
        @{ Command = "py"; Prefix = @("-3") },
        @{ Command = "python3"; Prefix = @() },
        @{ Command = "python"; Prefix = @() },
        @{ Command = "uv"; Prefix = @("run", "--no-project", "python") }
    )
    foreach ($candidate in $candidates) {
        if (-not (Get-Command $candidate.Command -ErrorAction SilentlyContinue)) { continue }
        $probeArguments = $candidate.Prefix + @("-c", "import sys; sys.exit(0 if sys.version_info >= (3, 8) else 1)")
        & $candidate.Command @probeArguments *> $null
        if ($LASTEXITCODE -eq 0) { return $candidate }
    }
    throw "Python 3.8+ is required to install agents. Install Python or uv, or re-run with -SkipAgents."
}

$python = Resolve-Python
$rendererArguments = $python.Prefix + @(
    (Join-Path $PSScriptRoot "install_agents.py"),
    "--target", $TargetPath,
    "--profile", $Profile,
    "--integration", $Integration
)
if ($DryRun) { $rendererArguments += "--dry-run" }
& $python.Command @rendererArguments
if ($LASTEXITCODE -ne 0) { throw "Agent installation failed." }