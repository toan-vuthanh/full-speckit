# Agent harness

**English** | [Tiếng Việt](HARNESS.md)

The harness decides, for each flow/role agent, **which model and effort** it runs with, **where** it may write/read, **what it must not modify**, **which MCP servers/tools** it may use, what its **cost limits** are, and records a **tool log**. The harness is rendered into the agent files at install time, so each agent CLI receives the configuration in its native form.

## 1. Components

| File | Location | Owner |
|---|---|---|
| `harness/harness.json` | Bundle | Full Speckit defaults |
| `harness/hooks/harness_hook.py` | Bundle → `.specify/harness/hooks/` | Claude Code hook: blocks writes/reads (including shell commands), writes the log |
| `harness/hooks/run-hook.sh` | Bundle → `.specify/harness/hooks/` | Hook launcher: picks Python automatically on Windows (Git Bash), macOS, Linux |
| `.specify/harness/overrides.json` | Project | Project team: overrides and additional policies (the installer only creates an empty file, never overwrites it) |
| `.specify/harness/effective.json` | Project | Generated: effective configuration per agent, read by the hook |
| `harness/run_workflow.py` | Bundle → `.specify/harness/` | Runs `specify workflow` in its own worktree, loads the policy into the agent's CLI ([section 6](#6-workflows-run-under-the-harness)) |
| `.specify/harness/workflow-claude-settings.json` | Project | Generated: Claude Code settings for workflow steps (hooks, permissions, deny) |
| `.specify/harness/.gitattributes` | Project | Keeps `run-hook.sh` in LF form when the repo uses `core.autocrlf` |
| `.claude/settings.json` → `permissions.deny` | Project | `Read(...)` rules for policies that apply to every agent (`claude` integration only) |
| `.specify/harness/logs/tool-usage.jsonl`, `workflow-runs.jsonl` | Project | Tool/MCP log and workflow run log (gitignored) |

To apply changes: edit `overrides.json` and then rerun

```powershell
.\agents\install-agents.ps1 -TargetPath <project> -Profile <profile> -Integration <agent>
```

```bash
python3 agents/install_agents.py --target <project> --profile <profile> --integration <agent>
```

The renderer needs Python 3.8+ (`py -3`, `python3`, `python`, or the `uv run` that bootstrap installed). The Claude Code hook does not hard-code the installing machine's Python command: `run-hook.sh` picks it at run time in the order `FULL_SPECKIT_HOOK_PYTHON` → `runtime.hookPython` → `py -3` (Windows) or `python3` → `python`/`python3` (skipping the Microsoft Store alias). On Windows, Claude Code runs hooks with Git Bash, so Git for Windows is required (bootstrap installs it).

Each hook run is one Python startup, about 0.25–0.3 seconds on Windows; the rule check itself takes only a few milliseconds. To reduce the number of runs, the pre-tool hook only catches file writes/edits and shell commands (Read/Grep/Glob are already blocked by `permissions.deny`), and the audit hook does not log Read/Grep/Glob. On Windows you can save roughly another 50 ms per run by setting `runtime.hookPython` (or the `FULL_SPECKIT_HOOK_PYTHON` variable) to the absolute path of `python.exe`, for example `C:\Users\<user>\AppData\Local\Programs\Python\Python313\python.exe`, which skips the `py -3` Python lookup.

## 2. Tier: model and effort by complexity

| Tier | Used for | Claude Code | Codex | Copilot |
|---|---|---|---|---|
| `low` | Reports, sync, PR descriptions, classification | `haiku`, effort `low` | reasoning `low` | session model |
| `medium` | Specs, implementing well-defined tasks, QA | `sonnet`, effort `medium` | reasoning `medium` | session model |
| `high` | Architecture, plan, security, brownfield, hard bugs | `opus`, effort `high` | reasoning `high` | session model |

Codex and Copilot keep the session model by default because model names differ by account; set `model` in overrides if you want to pin one.

The tier is chosen at two levels:

1. **Default per agent** (rendered into the agent file): SA, orchestrator, and the full-governed/new-project/brownfield flows use `high`; PM uses `low`; all other agents use `medium`.
2. **Per task** (at run time): before each step or delegation, the agent classifies complexity using `complexity` and `skillTiers`, takes the higher level, and then:
   - Claude Code: passes `model` + `effort` to the Agent tool;
   - Codex: `spawn_agent` with `agent_type`, `reasoning_effort` (and `model` if set);
   - Copilot: cannot change the model when calling a subagent, so the agent tells the user to pick a stronger model.

An agent never exceeds `maxTier`. For example, the `lean-economy` policy caps the `lean-delivery` profile at `medium`.

## 3. Enforcement level per agent CLI

| Mechanism | Claude Code | Codex | Copilot |
|---|---|---|---|
| Default model/effort | Enforced (`model`, `effort`) | Enforced (`model_reasoning_effort`, `model`) | `model` if configured |
| Per-task tier selection | Override on delegation | Override on spawn | Instruction |
| Turn limit (`maxTurns`) | Enforced when running as a subagent; for `claude --agent` not yet confirmed by Claude Code documentation | Instruction | Instruction |
| Write scope (`writePaths`) | Enforced by hook | Instruction | Instruction; `[]` → `edit` removed from `tools` |
| Protected areas (`denyWritePaths`) | Enforced by hook, takes precedence over `writePaths` | Instruction | Instruction |
| No writes outside the project (`outsideWritePaths`) | Enforced by hook | Instruction; workflow steps: `workspace-write` sandbox | Instruction; workflow steps: Copilot CLI restricts paths when not `--yolo` |
| Blocking secret reads (`denyReadPaths`) | `permissions.deny` (Read/Grep/Glob) + hook (shell commands); the hook also catches Read/Grep/Glob when the pattern is not in `permissions.deny` | Instruction | Instruction |
| Shell commands (Bash/PowerShell) | Hook checks heuristically | Instruction | Instruction |
| Blocking MCP servers (`mcp.deny`) | Enforced (`disallowedTools`) | Instruction | Enforced via `tools` |
| Blocking tools (`tools.deny`) | Enforced (`disallowedTools`) | Shell: `features.shell_tool = false`; other tools: instruction | Enforced via `tools` |
| Tool/MCP log (`audit`) | PostToolUse hook (file writes/edits, shell, skills, subagents, web, MCP; Read/Grep/Glob not logged) | No | No |
| When the harness fails (`failClosed`, `failClosedProfiles`) | Blocks for `full-governed`, allows for other profiles (default) | Not applicable | Not applicable |

"Instruction" means the rule lives in the agent's **Harness** section; the agent is asked to comply but the CLI does not block.

### When the harness takes effect (Claude Code)

The harness hooks live in the agent file's frontmatter, so they only run while a Full Speckit agent is running and the project folder has been trusted.

| How it runs | Hooks (write scope, protected areas, shell, audit) | `permissions.deny` (secret reads) |
|---|---|---|
| Chat window calls an agent (`@speckit-...`, "use agent ...") → runs as a subagent | Yes | Yes |
| `claude --agent speckit-...` (agent is the main session) | Yes, running together with the hooks in `settings.json` | Yes |
| Chat window, no agent called | **No** | Yes |
| `claude -p ...` or `claude -p --agent ...` (scripts, CI) | **No**: a `-p` session does not count as trusted, so Claude Code skips the frontmatter hooks, and `failClosed` has no effect either | Yes |
| `.specify/harness/run_workflow.py` (or `specify workflow` after `run_workflow.py env`) | Yes, the hooks are passed via `--settings` so they still run under `-p` | Yes |
| `specify workflow run` without the `run_workflow.py env` variables set | **No** | Yes |

Therefore:

- Open the project in interactive mode once and accept the trust dialog before using agents.
- Do not automate with `claude -p --agent speckit-...`. Run workflows through `run_workflow.py`; if you call `specify workflow` directly, set the variables with `run_workflow.py env` first.
- Work done directly in the chat window (without calling an agent) has no write guard; hand the work to an agent when you need the harness.

Limits to be aware of:

- **Claude Code – shell commands**: the hook parses `Bash`/`PowerShell` commands to find write targets (`>`, `>>`, `tee`, `cp`/`mv`/`ln`/`install`/`rsync`/`scp` including `-t`, `rm`, `mkdir`, `touch`, `sed -i`, `perl -i`, `dd of=`, `curl -o`, `wget -O`, `tar -C`, `unzip -d`, `find -delete`, `git checkout/restore/rm/mv/clean`, `Set-Content`, `Out-File`, `New-Item`, `Remove-Item`, `Copy-Item`, `Move-Item`...) and arguments pointing at secret files. It follows `cd`, `sh -c`/`bash -c`/`pwsh -Command`, `eval` and wrappers such as `sudo`, `env`, `xargs`. Deleting or moving a parent folder of a protected area (for example `rm -rf .claude`) is blocked too. For an agent with a write scope, a target the hook cannot work out (`$(...)`, backticks, an unknown variable, `xargs` input) is blocked; for other agents it is allowed. Inline code given to interpreters (`python -c`, `node -e`, `awk`) is only checked for mentions of protected paths. This is a heuristic check, not a sandbox: a script file the agent writes and then runs can still slip through. If you need full isolation, turn on Claude Code's sandbox/permissions.
- **Claude Code – workflow runs**: `run_workflow.py` also adds `Edit(...)` deny rules for the protected areas to `workflow-claude-settings.json`, so Claude Code enforces them itself in addition to the hook.
- **Worktree isolation**: a run's worktree has its own files but shares `.git` with the project (branches, tags, hooks, config). An agent in a worktree can therefore still change refs; `.git/**` is a protected area for that reason.
- **Claude Code – `permissions.deny`**: policies with `agents: ["*"]` (such as `secret-read-guard`) are added as `Read(...)` rules in `.claude/settings.json`. These rules apply to every Claude Code session in the project, including the main conversation, and Claude Code applies them itself to shell commands that read files and to search results. The installer only manages the rules it added (recorded in `effective.json`) and leaves the team's rules untouched. Turn this off with `runtime.claudeSessionDeny: false`.
- **Codex**: custom agents inherit the parent session's sandbox, approval mode and MCP servers; the agent file cannot change these settings (earlier versions wrote `sandbox_mode = "read-only"`, which Codex ignores, so it was removed). For read-only work, run the parent session with `codex --sandbox read-only`. Codex's `workspace-write` sandbox already keeps `.codex/` and `.agents/` read-only.
- **Copilot**: can only be restricted with the `tools` list (`read`, `edit`, `search`, `execute`, `agent`, `web`, `todo`, `<mcp-server>/*`). The list is only generated when the agent has tools/MCP blocked or is read-only; when there is a list, the MCP servers are taken from `.vscode/mcp.json` at install time, so rerun the installer after adding a new server.

## 4. Policy

A policy is an entry in the `policies` array, applied in order; later values override earlier ones (deny lists are accumulated).

| Field | Meaning |
|---|---|
| `id` | Required, unique. An override with the same `id` replaces the default policy |
| `description` | Description |
| `enabled` | `false` to disable (default `true`) |
| `agents` | List of agent-name globs, for example `["speckit-role-*"]` |
| `profiles` | Apply only to these profiles |
| `integrations` | Apply only to `claude`/`copilot`/`codex` |
| `tier` | Force the default tier |
| `budget.maxTurns` | Turn limit per run |
| `budget.maxTier` | Highest tier allowed |
| `access.writePaths` | Globs allowed for writing; `null` = unrestricted; `[]` = read-only |
| `access.denyWritePaths` | Globs that must not be modified, takes precedence over `writePaths` (protected areas) |
| `access.denyReadPaths` | Globs that must not be read |
| `access.outsideWritePaths` | Outside the project, writes are allowed only to these globs (absolute paths, `~/`, `$TMP/`); not declared = no restriction outside the project, except for agents with `writePaths` |
| `mcp.deny` | MCP server names that must not be used |
| `tools.deny` | Tool names that must not be used (Claude Code names such as `WebFetch`, `Bash`, or Copilot aliases such as `web`, `execute`) |
| `audit` | Write the tool/MCP log |
| `instructions` | Free-form instructions added to the agent; use for any mechanism that has no dedicated field yet |

Globs follow gitignore style: `**` spans multiple folders, `*` matches within one folder; a pattern without `/` matches the file name anywhere; a pattern starting with `/` is relative to the project root (`/*.md` means only markdown files at the root); `~/` is the home folder; `$TMP/` is the system temp folder. On Windows and macOS, matching is case-insensitive.

### Runtime

| `runtime` key | Default | Meaning |
|---|---|---|
| `hookPython` | `null` | Python command tried first for the hook, for example `"python3"`, `"py -3"` or the absolute path to `python.exe` (fastest on Windows). Only simple commands are accepted (no quotes, no paths containing spaces) |
| `hookTimeout` | `30` | Seconds Claude Code waits for the harness hook (1-600), written to the `timeout` of every PreToolUse/PostToolUse hook in the agents and `workflow-claude-settings.json`. The hook runs in under 1 second; this limit prevents a hung Python from hanging every file write. On timeout: failClosed profiles block the tool, other profiles allow it |
| `failClosed` | `false` | `true`: when the hook cannot read the payload/configuration, cannot find Python, or exits without a verdict (a crash), block the tool instead of allowing it, for every profile. Comes with `onFailure: block` (Claude Code v2.1.295+) to block even when the hook fails to start. Independently of this setting, a missing or corrupt `.specify/harness/effective.json` always blocks a Full Speckit agent's tools; rerun the installer to restore it |
| `failClosedProfiles` | `["full-governed"]` | Profiles that always run failClosed. Set `[]` to go back to allowing |
| `claudeSessionDeny` | `true` | Add the `Read(...)` rules of policies that apply to every agent to `.claude/settings.json` |

### Default policies

| Policy | On | Applies to | Content |
|---|:-:|---|---|
| `budget-role-turns` | ● | Role agents | `maxTurns` 60 |
| `budget-flow-turns` | ● | Flow agents, orchestrator | `maxTurns` 150 |
| `lean-economy` | ● | lean-delivery profile | `maxTier` medium |
| `cost-awareness` | ● | Flow agents | Report tokens and tiers used |
| `secret-read-guard` | ● | All agents | Do not read `.env`, `secrets/` and `secrets.*`, keys and keystores (`*.pem`, `*.key`, `*.p12`, `*.jks`, `id_rsa*`...), `*.tfvars`, `.npmrc`, `.pypirc`, `.netrc`, `.git-credentials`, kubeconfig, `~/.ssh/`, cloud CLI credentials (`~/.aws`, `~/.azure`, `~/.config/gcloud`, `~/.kube/config`, `~/.docker/config.json`), `~/.full-speckit/secrets/` |
| `project-boundary` | ● | All agents | Do not write outside the project, except `$TMP/**` |
| `protect-agent-config` | ● | All agents | Do not modify `.specify/harness/`, `.specify/full-speckit/`, agent definitions, skills, Claude commands and hooks, Claude/Codex/MCP/VS Code configuration, extension scripts/commands, Spec Kit state, `.git/`, git hooks (`.husky/`, `.pre-commit-config.yaml`) and `.envrc` |
| `protect-ci-pipelines` | ● | BE, FE, FS, SP | Do not modify CI pipelines (`.github/workflows/`, `.gitlab-ci.yml`, `azure-pipelines.yml`, `Jenkinsfile`, `.circleci/`); DevOps keeps write access |
| `write-scope-orchestrator` | ● | Orchestrator | Write only `.specify/memory/**`, `specs/status.json` |
| `write-scope-management` | ● | PM, PO/BA | Write only `specs/`, `.specify/`, `docs/`, `/*.md` |
| `write-scope-architect` | ● | SA | As above + `poc/**` |
| `write-scope-qc` | ● | QC | As above + `qa/**`, `test-results/**`, `playwright-report/**` |
| `tool-usage-audit` | ● | All agents | Log tool/MCP usage (except Read/Grep/Glob) |
| `jira-mcp-restricted` | | Roles except PM, SP | Block the `atlassian` MCP (also under a prefixed name such as `claude_ai_atlassian` or a plugin's server) |
| `no-web-for-builders` | | BE, FE, FS | Block `WebFetch`, `WebSearch` |

`protect-agent-config` does not lock `CLAUDE.md`, `AGENTS.md`, `.github/copilot-instructions.md` or `.specify/templates/` because Spec Kit's `agent-context` extension and `speckit-brownfield-bootstrap` update these files. Teams that want to lock them can add them to `denyWritePaths` via overrides.

## 5. Customizing with `overrides.json`

Overrides are merged into the defaults: `tiers`, `agents`, `runtime`, `workflowRuns` are deep-merged; `skillTiers`, `complexity` are replaced key by key; `policies` are replaced by `id` or added.

Change models, pin a model for Copilot and Codex:

```json
{
  "tiers": {
    "high": {
      "claude": { "effort": "xhigh" },
      "copilot": { "model": "Claude Opus 4.5 (copilot)" },
      "codex": { "model": "gpt-5.5", "reasoning_effort": "high" }
    }
  }
}
```

Raise the default tier of a role:

```json
{ "agents": { "speckit-role-be": { "tier": "high" } } }
```

Enable a sample policy and add a customer-specific policy:

```json
{
  "policies": [
    {
      "id": "jira-mcp-restricted",
      "enabled": true,
      "agents": ["speckit-role-po-ba", "speckit-role-sa", "speckit-role-be", "speckit-role-fe", "speckit-role-fs", "speckit-role-qc", "speckit-role-do"],
      "mcp": { "deny": ["atlassian"] }
    },
    {
      "id": "customer-review",
      "agents": ["speckit-role-be", "speckit-role-fe", "speckit-role-fs"],
      "instructions": "Every PR must have a customer reviewer assigned and a link to the test evidence."
    }
  ]
}
```

Widen QC's write scope so it can write automated tests:

```json
{
  "policies": [
    {
      "id": "write-scope-qc",
      "agents": ["speckit-role-qc"],
      "access": { "writePaths": ["specs/**", ".specify/**", "docs/**", "/*.md", "qa/**", "tests/**", "e2e/**", "test-results/**"] }
    }
  ]
}
```

Lock additional agent instruction files (this replaces the default policy's entire list, so copy the existing entries back in):

```json
{
  "policies": [
    {
      "id": "protect-agent-config",
      "agents": ["*"],
      "access": { "denyWritePaths": [".specify/harness/**", ".claude/agents/**", ".claude/skills/**", ".claude/settings.json", "CLAUDE.md", "AGENTS.md"] }
    }
  ]
}
```

Block when the harness fails and specify the Python command for the hook:

```json
{ "runtime": { "failClosed": true, "hookPython": "python3" } }
```

Let the `full-governed` profile allow tools when the harness fails (for example on a machine without Git Bash yet):

```json
{ "runtime": { "failClosedProfiles": [] } }
```

Each machine can also set the `FULL_SPECKIT_HOOK_PYTHON` environment variable (highest priority, no reinstall needed).

## 6. Workflows run under the harness

Steps of `specify workflow run` are not flow/role agents: the Spec Kit engine calls `claude -p`, `codex exec` or `copilot -p` directly, with nobody approving permissions. `.specify/harness/run_workflow.py` brings these steps under the same policies:

1. **Isolation with a git worktree**: each run gets a `speckit/<name>-<timestamp>` branch and its own worktree in `../<project>-worktrees/`. The working checkout is not touched; to discard the result, just delete the worktree.
2. **Policies for the virtual agent `speckit-workflow`**: every policy with `agents: ["*"]` (`secret-read-guard`, `protect-agent-config`, `project-boundary`, `tool-usage-audit`) applies to workflow steps. For a workflow-specific policy, declare `agents: ["speckit-workflow"]`.
3. **Loaded into the agent's CLI** via the `SPECKIT_INTEGRATION_*_EXTRA_ARGS` variables that Spec Kit supports:

| Agent | How it is applied | Enforcement level |
|---|---|---|
| Claude Code | `--settings .specify/harness/workflow-claude-settings.json --setting-sources project,local`: harness hooks (failClosed per profile), `acceptEdits`, shell allowed, secret deny and `denyCommands`; user-level hooks/plugins are not loaded | Hooks enforced as for role agents |
| Codex | `--sandbox workspace-write`, `network_access` per `allowNetwork` | Codex's sandbox blocks writes outside the workspace at the operating-system level |
| Copilot | `--yolo` turned off (`SPECKIT_COPILOT_ALLOW_ALL_TOOLS=0`), `--allow-tool=write`, `--allow-tool=shell`, `--deny-tool=shell(<command>)`, `--allow-all-urls` when `allowNetwork` | Copilot CLI restricts files to the working folder and the temp folder |

Configuration lives in the `workflowRuns` key of `harness.json` (override it via `overrides.json`):

| Key | Default | Meaning |
|---|---|---|
| `isolation` | `"worktree"` | `"in-place"`: run directly in the current checkout |
| `worktreeDir` | `"../{project}-worktrees"` | Folder holding the worktrees, relative to the repo root; `{project}` is the repo folder name |
| `branchPrefix` | `"speckit/"` | Branch prefix for each run |
| `allowNetwork` | `true` | `false`: Codex has no network, Claude is blocked from `WebFetch`/`WebSearch`, Copilot may not browse URLs. Commands such as `npm install` in the implement step will fail |
| `denyCommands` | `git push`, `git reset --hard`, `git clean -f`, `git checkout --` | Blocked shell command prefixes: Claude via `permissions.deny`, Copilot via `--deny-tool`; Codex has no equivalent mechanism |

Example for a project with sensitive data:

```json
{ "workflowRuns": { "allowNetwork": false, "denyCommands": ["git push", "git reset --hard", "git clean -f", "git checkout --", "curl", "Invoke-WebRequest"] } }
```

Limits: the hook's handling of shell commands is still a heuristic check, and Claude Code/Copilot have no operating-system sandbox. If you need full isolation (network, credentials), run the workflow in a container or on a separate dev machine. Detailed usage: [WORKFLOW.en.md](WORKFLOW.en.md).

## 7. Tool log and cost

The log records file writes/edits, shell commands, skills, subagents, web and MCP; Read/Grep/Glob are not logged, to avoid one extra Python startup per read. Each line in `.specify/harness/logs/tool-usage.jsonl` contains the time, agent, tool, MCP server (if any), file path, the program name for `Bash`/`PowerShell` (arguments are not stored, to avoid leaking secrets), and the skill/subagent called. Use it to tally MCP/tool usage by role, together with `speckit-token-analyzer-report` to track cost.

## 8. Adding a new mechanism

- A mechanism that only needs instructions: add a policy with `instructions`; it applies immediately to all three CLIs.
- A mechanism that needs native enforcement: add a field to the policy, handle it in `effective_rules`/`render` in `agents/install_agents.py` (and in the hook if needed), add the field name to the renderer's `POLICY_KEYS`/`ACCESS_KEYS`/`RUNTIME_KEYS`/`WORKFLOW_RUN_KEYS` and the corresponding list in `checks/validate-bundle.ps1`, then update the tables in sections 3 and 4.

After changing the harness, run:

```powershell
.\checks\validate-bundle.ps1
python -m unittest discover -s tests -v
```
