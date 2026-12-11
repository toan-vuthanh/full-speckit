# Full Speckit 4.0.0 user guide

**English** | [Tiếng Việt](GUIDE.md)

This document is for delivery teams (PM, PO/BA, SA, developer, QC, DevOps, support) applying Full Speckit to customer project repositories. Read sections 1-5 to install; sections 6-8 for day-to-day work.

## 1. What Full Speckit is

Full Speckit is a reusable installer around [GitHub Spec Kit](https://github.com/github/spec-kit) for the Spec-Driven Development (SDD) process: every change goes spec → plan → tasks → code → verification, with two-way traceability to tickets and PRs.

| Component | Contents |
|---|---|
| Spec Kit CLI | Pinned `1.4.5` (`prerequisites.lock.json`) |
| Extension | 22 extensions pinned by Git tag (`extensions.lock.json`) |
| Profile | 5 profiles selecting the extension set by project type (`profiles/`) |
| Agent | 6 flow agents + 9 role agents (`agents/`) |
| Harness | Model/effort tiers, budget, write/read scope, MCP/tools, logs (`harness/`) |
| Workflow | `full-speckit-delivery` with mandatory gates, per-profile overlays, governance presets (`workflows/`, `bundles/`, `presets/`) |
| Lifecycle | Traceability and drift, bug reports from incidents, retro, project memory, fleet (`tools/`) |
| Agent CLI | Claude Code, GitHub Copilot, Codex |

Inside a project, you work through two layers:

- **Skill** `speckit-*`: each small step (for example `speckit-specify`, `speckit-plan`, `speckit-qa-run`).
- **Agent**: knows the order of the skills and who may do which step. A flow agent runs the whole process; a role agent plays one team member; the orchestrator picks the right agent.

## 2. Prerequisites

| Requirement | Notes |
|---|---|
| Windows 10/11 + PowerShell 5.1+ | `bootstrap.ps1` installs Git, uv, Spec Kit via WinGet if missing |
| macOS 11+ | `bash bootstrap.sh --offline` installs uv, Python, Spec Kit from the offline bundle; only Xcode Command Line Tools (Git) are needed |
| Linux | Install Git, uv, Spec Kit `1.4.5+`, `python3` yourself first, then use `install.sh` |
| Python 3.8+ | Needed to install agents/harness and to run Claude Code hooks; Windows uses `py -3`/`python` or falls back to `uv run` |
| Agent CLI | Claude Code, Copilot (VS Code/CLI) or Codex, already signed in. Bootstrap does not install it or sign in for you |
| Jira (optional) | Jira URL, project key, Personal Access Token; `uvx` to run `mcp-atlassian` |
| Network | Access to GitHub to download extensions by tag |

Before applying it for a customer, confirm the policy on AI, MCP, extension licenses and data residency ([CUSTOMER-ADOPTION.en.md](CUSTOMER-ADOPTION.en.md)).

## 3. Choosing a profile

| Situation | Profile | Entry-point agent |
|---|---|---|
| PoC, spike, small change, very small team | `lean-delivery` | `speckit-flow-lean-delivery` |
| New project, no Jira | `new-project` | `speckit-flow-new-project` |
| Taking over legacy code, maintenance, bugfix, upgrade, no Jira | `brownfield-maintenance` | `speckit-flow-brownfield-maintenance` |
| Work starts and ends in Jira | `jira-support` | `speckit-flow-jira-support` |
| Unsure, many kinds of work, full governance needed | `full-governed` (recommended) | `speckit-flow-orchestrator` |

Extensions by profile:

| Extension | lean | new-project | brownfield | jira-support | full |
|---|:-:|:-:|:-:|:-:|:-:|
| doctor, discovery, tinyspec, verify, qa, pr-bridge, bug | ● | ● | ● | ● | ● |
| security-review, ci-guard, token-analyzer, roadmap, scope, orchestrator, refine | | ● | ● | ● | ● |
| arch, assess | | ● | ● | | ● |
| github-issues, github | | ● | | | ● |
| brownfield, bugfix, ripple | | | ● | ● | ● |
| jira | | | | ● | ● |

Regulated or internet-facing systems: do not use `lean-delivery`, because this profile has no security-review and ci-guard.

## 4. Installation

Run from the bundle folder. See all parameters with `.\bootstrap.ps1 -Help` or `.\install.ps1 -Help`.

### 4.1 Windows

```powershell
# Preview, without changing the machine or the project
.\bootstrap.ps1 -TargetPath C:\working\customer-project -Profile full-governed -Integration claude -Force -DryRun

# Real install
.\bootstrap.ps1 -TargetPath C:\working\customer-project -Profile full-governed -Integration claude -Force
```

Replace `claude` with `copilot` or `codex`. `-Force` is needed when the project folder already has content.

Bootstrap does: check/install Git, uv, Spec Kit → `specify init` → install the profile's extensions → install agents → validate.

### 4.2 macOS/Linux

```bash
bash install.sh --target /work/customer-project --profile full-governed --integration claude --force
```

Because it is called through `bash`, no `chmod` is needed, even when the bundle was extracted from a zip (a zip created on Windows does not keep execute permissions).

### 4.3 Connecting Jira

```powershell
$env:JIRA_PERSONAL_TOKEN = Read-Host "Jira PAT" -AsSecureString |
  ForEach-Object { $p = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($_); try { [Runtime.InteropServices.Marshal]::PtrToStringBSTR($p) } finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($p) } }

.\bootstrap.ps1 -TargetPath C:\working\customer-project -Profile jira-support -Integration claude -Force `
  -ConfigureJira -JiraUrl https://jira.customer.example -JiraProjectKey PROJ

Remove-Item Env:JIRA_PERSONAL_TOKEN
```

The PAT is stored outside the repository at `~/.full-speckit/secrets/jira-<project>.env`. Claude Code and Codex register the MCP server via their CLI; Copilot writes to `.vscode/mcp.json`. An existing registration is replaced only when `-ReplaceMcpServer` is added.

### 4.4 Common parameters

| Parameter | Effect |
|---|---|
| `-DryRun` | Print the plan, change nothing |
| `-SkipInit` | Skip `specify init` (project already has `.specify/`) |
| `-ReinstallExtensions` | Reinstall extensions even if the right version is already present |
| `-SwitchIntegration` | Change the agent CLI of an already installed project |
| `-SkipAgents` / `--skip-agents` | Do not install flow/role agents |
| `-SkipWorkflows` / `--skip-workflows` | Do not install the profile's bundle (governance preset, workflow, overlay) |
| `-PrerequisitesOnly` | Only prepare Git, uv, Spec Kit |

## 5. Checking after installation

```powershell
.\checks\validate-install.ps1 -TargetPath C:\working\customer-project -Profile full-governed -Integration claude
```

Then, inside the project, run the `speckit-doctor-check` skill (Claude/Copilot: `/speckit-doctor-check`; Codex: `$speckit-doctor-check`).

The project after installation:

```text
customer-project/
  .specify/
    extensions/              # 22 extensions (do not edit by hand)
    presets/                 # governance preset (except lean-delivery)
    workflows/               # full-speckit-delivery, bugfix, assess + the profile's overlay
    memory/constitution.md   # project principles - must be filled in
    integration.json
  .claude/skills/  | .github/skills/  | .agents/skills/    # speckit-* skills
  .claude/agents/  | .github/agents/  | .codex/agents/     # flow + role agents
  specs/                     # created when you start writing specs
```

## 6. Working with agents

### 6.1 Getting started

| Agent CLI | How to start |
|---|---|
| Claude Code | `claude --agent speckit-flow-orchestrator` (full-governed) or `claude --agent speckit-flow-<profile>` |
| GitHub Copilot | Open Copilot Chat, choose the `speckit-flow-...` agent in the agent picker |
| Codex | Trust the project, open `codex`, ask "spawn agent speckit-flow-orchestrator ..." |

With Claude Code, always run the orchestrator/flow agent on the main thread with `--agent`: Claude Code does not let a subagent call further subagents, so only the agent on the main thread can delegate work to role agents.

The first time you open the project in Claude Code, accept the folder trust dialog: until it is trusted, Claude Code skips the agent's harness hooks (write scope, protected areas, audit). Do not run agents with `claude -p --agent ...`, because a `-p` session does not count as trusted ([HARNESS.en.md](HARNESS.en.md#when-the-harness-takes-effect-claude-code)).

### 6.2 Three kinds of agent

| Kind | Agent | Use when |
|---|---|---|
| Orchestrator | `speckit-flow-orchestrator` | Unsure which process to run; several kinds of work at once |
| Flow | `speckit-flow-<profile>` | You know the kind of work and want to run the full process |
| Role | `speckit-role-pm`, `-po-ba`, `-sa`, `-be`, `-fe`, `-fs`, `-qc`, `-do`, `-sp` | You only need one role to do one thing |

Each role may only use a set of skills. A request outside its permissions is refused with a suggestion of the responsible role. Full matrix: [AGENTS.en.md](AGENTS.en.md).

### 6.3 Approval gates

The agent always stops and asks you before:

- finalizing a spec, acceptance criteria, scope or estimate sent to the customer;
- creating/editing issues, changing status or commenting on Jira/GitHub;
- pushing, opening a PR, deploying, running migrations on real data;
- accepting an exception for a merge-blocking security finding.

Answer clearly "approve", "change ...", or "stop". The agent does not bypass a gate on its own.

### 6.4 Harness: model, effort, permissions and cost

Each agent has a default tier (`low`/`medium`/`high` → model and effort) and raises/lowers the tier according to the complexity of each step: architecture, plan, security, brownfield and hard bugs use `high`; reports, syncing and PR descriptions use `low`. The harness also limits the number of turns and the file write scope (PM/PO/BA/SA/QC do not edit product code), blocks reading secret files and logs tool/MCP usage.

When an agent reports "Harness: ... không được ghi ..." ("... may not write ..."), that is an intentional rule: hand that step to the responsible role, or loosen the policy in `.specify/harness/overrides.json` and rerun `agents/install-agents.ps1`. Details and examples: [HARNESS.en.md](HARNESS.en.md).

### 6.5 Example requests

| Goal | Send to | Example |
|---|---|---|
| Unsure where to start | Orchestrator | "The customer wants to add QR payment to the app. How do we start?" |
| Handle a ticket | Orchestrator or `speckit-flow-jira-support` | "Handle PROJ-1234" |
| Take over legacy code | `speckit-flow-brownfield-maintenance` | "Onboard this repository, capture a baseline and reconstruct the architecture" |
| Write a spec | `speckit-role-po-ba` | "Write a spec for the appointment booking feature from these meeting minutes: ..." |
| Review architecture/plan | `speckit-role-sa` | "Review the plan of specs/004-booking, focusing on security" |
| Implement | `speckit-role-be` / `-fe` / `-fs` | "Implement the remaining backend tasks of specs/004-booking" |
| Testing | `speckit-role-qc` | "Run verify and QA for specs/004-booking, save evidence" |
| Project status | `speckit-role-pm` | "Report the status of every feature and file conflicts" |

### 6.6 Running with a gated workflow

For a standard feature, you can let the Spec Kit engine run the chain specify → plan → tasks → analyze → implement → verify/QA instead of an agent coordinating it. Gates are engine steps, so they cannot be skipped; each agent step comes with an artifact check.

```powershell
# First time: commit .specify/ and the agent/skill folders, because the worktree only contains committed files
py -3 .specify\harness\run_workflow.py run "Feature description"
py -3 .specify\harness\run_workflow.py resume <run_id> --approve review-spec
```

The launcher creates a separate worktree and branch for each run, then applies the harness to the workflow steps. For Claude Code that means hooks and pre-approved permissions; Codex runs in the `workspace-write` sandbox; Copilot drops `--yolo`. The agent may not write outside the project or `git push`. Review the artifacts in the worktree, then open the PR from that branch yourself. Details on gates, resume, policies and customization: [WORKFLOW.en.md](WORKFLOW.en.md).

### 6.7 Traceability, incidents and retro

```powershell
python .specify/full-speckit/trace.py check --feature 001                 # requirements missing tasks/tests, drift
python .specify/full-speckit/trace.py evidence 001-login                  # evidence for acceptance/audit
python .specify/full-speckit/ops.py intake .\alert.log --title "500 error on login" --source alert
python .specify/full-speckit/ops.py retro 001 --save-lessons
```

Write the requirement ID in tasks (`(FR-001)`), tests (`001:FR-001`) and commits (`001 T012: ...`) so the tools can connect the links of the chain. The project's lessons and conventions live in `.specify/memory/project-memory.md`; agents read this file before working. Details and CI templates: [LIFECYCLE.en.md](LIFECYCLE.en.md).

## 7. Common scenarios

Each scenario lists the main skills; the corresponding agent runs them in the right order with the right gates. Step-by-step details: [USAGE.en.md](USAGE.en.md).

### 7.1 New project

Agent: `speckit-flow-new-project` or `speckit-flow-full-governed`.

1. **Foundation (once)**: `doctor-check` → `constitution` → `security-review-init` → `roadmap-write` → discovery when needed → `arch-full-generate` → `ci-guard-gate`.
2. **Each feature**: `specify` → `clarify` (finalize acceptance criteria) → `scope-estimate` (finalize scope) → `plan` + `security-review-plan` → `tasks` + `security-review-tasks` → create issues → `analyze` + `ci-guard-check` → `implement` → `verify-run`, `qa-run`, `security-review-branch` → `pr-bridge-generate`.
3. **Close-out**: `roadmap-debrief`, `ci-guard-drift`, `orchestrator-sync`, `token-analyzer-report`.

### 7.2 Taking over an existing project

Agent: `speckit-flow-brownfield-maintenance`.

1. Check out the correct handover branch, run the existing build/tests, record a baseline.
2. `brownfield-scan` → `discovery-codebase` → `arch-full-reverse` → `brownfield-bootstrap` → `brownfield-validate` → review the constitution.
3. Do not rewrite all documentation: each module is reverse-specced (`brownfield-migrate`) only when work touches it.

### 7.3 Bug

`bugfix-report` → `discovery-codebase-api-imp` (narrow down to file:line) → `bugfix-patch` → implement + reproduction test → `bugfix-verify` → `verify-run` → `ripple-scan` → `qa-run` → `security-review-branch` → PR.

### 7.4 Jira ticket

Agent: `speckit-flow-jira-support`.

Read the ticket via MCP → `tinyspec-classify` → branch containing the Jira key → (approve) In Progress → handle by type (question / bug / small change / feature) → verify, QA, ripple, security → PR → `jira-sync-status` → (approve) comment with summary, scope, test evidence, PR link, limitations, deployment note → close only when the acceptance criteria are met and deployment follows the customer's workflow.

### 7.5 Small change or PoC

`tinyspec-classify` → `tinyspec-tinyspec` (approve) → `tinyspec-implement` → `verify-run` → `qa-run` → `pr-bridge-generate`. If classify returns full SDD, the agent switches to the full spec flow.

### 7.6 Mid-stream change request

`refine-update` (PO/BA) → `refine-diff` → `scope-creep` (PM, confirm with the customer) → `refine-propagate` (SA) → `refine-status` → rerun `analyze` before continuing implementation.

### 7.7 Several features in parallel

`orchestrator-status` (dashboard) → `orchestrator-next` (task priority) → `orchestrator-conflicts` before letting several people/agents implement at the same time. Features touching the same files must be done sequentially.

### 7.8 Organizing spec folders

Each independently releasable outcome is one folder in `specs/`; the roadmap holds the relationships between them:

```text
.specify/memory/roadmap.md
specs/
  001-destination-platform/   # large capability
  002-attraction-detail/      # vertical slice
  003-theme-refresh/          # independent change
```

## 8. Quality gate before merge

- Requirements and acceptance criteria trace to tasks and tests.
- `analyze` has no remaining critical findings.
- `verify-run` and the test suite pass.
- QA evidence is stored according to the project's rules.
- Merge-blocking security findings are resolved or have an approved exception.
- Jira/GitHub Issue, spec, code and PR are linked both ways.
- `ci-guard-drift` reports no unexplained drift.

## 9. Updating and customizing

| Task | How |
|---|---|
| Update the bundle for a project | Rerun bootstrap/install with the same profile and integration (add `-SkipInit`) |
| Update agents only | `.\agents\install-agents.ps1 -TargetPath <project> -Profile <profile> -Integration <agent>` or `python3 agents/install_agents.py --target ... --profile ... --integration ...` |
| Change agent CLI | Add `-SwitchIntegration`; see [MULTI-AGENT.en.md](MULTI-AGENT.en.md) |
| Change model/effort, permissions, policy | Edit `.specify/harness/overrides.json`, rerun `agents/install-agents.ps1`; see [HARNESS.en.md](HARNESS.en.md) |
| Customize an agent | Copy the agent file to a new name and edit it. Files with the `Managed by Full Speckit` line are overwritten on reinstall; files without this line are left untouched |
| Change profiles/extensions for an organization | Fork the bundle, edit `profiles/` and `agents/profiles/`, run `.\checks\validate-bundle.ps1`; release process: [MAINTAINER.en.md](MAINTAINER.en.md) |

Changing the profile or integration does not delete old agents automatically; delete them by hand if no longer used.

## 10. Troubleshooting

| Symptom | Cause / fix |
|---|---|
| `Target is not empty` | Add `-Force` when installing into a project that already has code |
| `Target uses integration 'x', but 'y' was requested` | Add `-SwitchIntegration` if you really want to change the agent CLI |
| Extension reports a missing command file | The installer reinstalls it automatically; if it still fails, run with `-ReinstallExtensions` |
| `Agent '...' exists without the Full Speckit marker` | The project has a user-created agent file with the same name; rename or delete that file to get the bundle's version |
| Agent reports `SKIPPED - skill chưa cài` ("skill not installed") | The current profile does not have that extension; use a larger profile or skip the step |
| Claude: flow agent does not delegate to role agents | The agent is running as a subagent; start it with `claude --agent <name>` |
| Claude: agent can write to protected areas, `tool-usage.jsonl` has no new lines | The project is not trusted or is running `claude -p`; open it interactively and accept the trust dialog |
| Claude: agent runs slowly on Windows | Each hook run starts Python (~0.3 seconds); set `runtime.hookPython` to the absolute path of `python.exe` and rerun the installer |
| Claude: every Write/Edit hangs for a very long time (minutes to hours) | A Claude Code plugin's PreToolUse hook hangs (for example `impact-analysis` loops forever on Windows when the project has no `.git`/`package.json`). Run `python .specify/full-speckit/env_check.py --probe` to find the plugin. Fix it with `git init` in the project, or disable that plugin for the project: `"enabledPlugins": {"<plugin>@<marketplace>": false}` in `.claude/settings.json` |
| `WARN [pyyaml]` or `resolve-template` reports PyYAML missing | Install it for the same Python that Spec Kit uses (`python3` → `python` → `py -3`): the command is printed in the warning, for example `python3 -m pip install pyyaml`; or set `SPECKIT_PYTHON_EXECUTABLE` to a `python.exe` that already has PyYAML |
| `Validation failed: project is not a git repository` | Run `git init` in the project (the installer does it automatically when git is available) |
| Codex does not see the agent | Trust the project; ask explicitly "spawn agent <name>" |
| Jira MCP does not work | Check `uvx` and the file `~/.full-speckit/secrets/jira-<project>.env`, rerun with `-ConfigureJira -ReplaceMcpServer` |
| Project structure error | Run `speckit-doctor-check` and follow its recommendations |
| `Python 3.8+ is required to install agents` | Install Python or uv; or run with `-SkipAgents` |
| `Harness: agent ... không được ghi/đọc ...` ("... may not write/read ...") | Harness rule; hand it to the responsible role or loosen the policy in `overrides.json` |
| `Harness: agent ... không được ghi ra ngoài project` ("... may not write outside the project") | `project-boundary` policy: write only inside the project or the temp folder. Loosen it with `outsideWritePaths` in `overrides.json` |
| Every tool is blocked with a harness error (`full-governed` profile) | The hook cannot start (missing Git Bash/Python) while this profile runs failClosed; install the missing pieces, or set `runtime.failClosedProfiles: []` |
| `Harness error: ...` when installing agents | `overrides.json` is wrong: invalid tier/policy key or broken JSON |
| Workflow stops at `check-spec`/`check-plan`... | The agent could not create the artifact (usually due to missing permissions in non-interactive mode); see [WORKFLOW.en.md](WORKFLOW.en.md#troubleshooting) |
| `Validation failed: preset/workflow/overlay ...` | The profile's bundle is not fully installed; rerun the installer (without `-SkipWorkflows`) |

## 11. Security

- Do not commit tokens, passwords, `.env`, secrets folders or the agent's user configuration (`.claude.json`...).
- Do not put credentials in `CLAUDE.md`, `AGENTS.md`, Copilot instructions, skills or agents.
- Turn on automatic hooks for the whole team only after piloting a small feature and reviewing it with the customer.

## 12. Related documents

| Document | Contents |
|---|---|
| [README.md](../README.md) | Overview and quick install commands |
| [USAGE.en.md](USAGE.en.md) | Detailed step-by-step end-to-end workflow |
| [AGENTS.en.md](AGENTS.en.md) | Agent catalog, routing rules, role × skill permission matrix |
| [HARNESS.en.md](HARNESS.en.md) | Model/effort tiers, cost, write/read, MCP/tool policies, overrides |
| [WORKFLOW.en.md](WORKFLOW.en.md) | The `full-speckit-delivery` workflow: steps, gates, agent permissions, resume, overlays |
| [MULTI-AGENT.en.md](MULTI-AGENT.en.md) | Claude Code, Copilot, Codex and switching integration |
| [CUSTOMER-ADOPTION.en.md](CUSTOMER-ADOPTION.en.md) | Onboarding checklist for customer projects |
| [MAINTAINER.en.md](MAINTAINER.en.md) | Upgrading extensions, releasing the bundle |
## Offline installation (no Internet)

1. Get the file `full-speckit-offline-<version>-win_amd64.zip` from the maintainer and extract it.
2. Run:
   ```powershell
   .\bootstrap.ps1 -Offline -TargetPath C:\project -Profile full-governed -Integration claude
   ```
   Bootstrap uses the uv, Python 3.12 and `specify-cli` wheel shipped in `vendor/offline`, and does not call WinGet, PyPI or GitHub.
   Python is copied to `%LOCALAPPDATA%\FullSpeckit`, so the extracted folder can be deleted after installation.
3. If the machine already has `specify`, just run `.\install.ps1 -Offline ...` (or `bash install.sh --offline` on Linux/macOS, using the extension mirror).

### macOS

1. Get the file `full-speckit-offline-<version>-macos-all.zip` (Apple Silicon + Intel) and extract it.
2. Install the Xcode Command Line Tools if not present (needed for Git): `xcode-select --install`, or when offline install a pre-downloaded "Command Line Tools for Xcode" `.dmg` file from developer.apple.com.
3. Run:
   ```bash
   bash bootstrap.sh --offline --target ~/project --profile full-governed --integration claude --force
   ```
   Bootstrap checks `SHA256SUMS.txt`, removes the Gatekeeper quarantine flag, installs uv into `~/.local/bin`, Python 3.12 into `~/.local/share/full-speckit/` and the Spec Kit CLI from the wheel in `vendor/offline-macos`. If the machine's `python3` has no PyYAML, bootstrap sets `SPECKIT_PYTHON_EXECUTABLE` to point at the bundled Python; if the machine has no usable `python3`, bootstrap creates `~/.local/bin/python3`. The `export` lines are appended to `~/.zshrc` (or `~/.bash_profile`); open a new terminal after installation.
4. The extracted folder can be deleted after installation.

Not available offline: Jira MCP (`-ConfigureJira`) and the AI agents themselves, because both need the network at run time. The `doctor` and `orchestrator` extensions are not in the offline bundle (upstream has no license allowing redistribution); an offline install skips them with a warning, rerun the installer when online to add them.
