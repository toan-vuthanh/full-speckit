# Agents by profile and role

**English** | [Tiếng Việt](AGENTS.md)

The bundle installs two groups of agents into the project, rendered for the chosen integration:

| `-Integration` | Folder | Format |
|---|---|---|
| `claude` | `.claude/agents/<name>.md` | Markdown + Claude Code subagent frontmatter |
| `copilot` | `.github/agents/<name>.agent.md` | GitHub Copilot custom agent |
| `codex` | `.codex/agents/<name>.toml` | Codex custom agent (`name`, `description`, `developer_instructions`) |

The single source lives in the bundle: `agents/definitions/*.md` (agent content), `agents/shared/*.md` (common rules and per-agent-CLI runtime, appended to the end of each agent), `agents/profiles/<profile>.txt` (which agents are installed with which profile). In the definitions, `{{INVOKE}}` is replaced with `/` (Claude, Copilot) or `$` (Codex), and `{{SKILLS_DIR}}` with the integration's skills folder.

## Flow agents - one agent per profile

| Agent | Profile | Purpose |
|---|---|---|
| `speckit-flow-lean-delivery` | lean-delivery | PoC, small changes: classify → tinyspec or specify/plan/tasks → implement → verify → QA → PR |
| `speckit-flow-new-project` | new-project | Greenfield: foundation, discovery, 4+1, spec → close-out, GitHub Issues |
| `speckit-flow-brownfield-maintenance` | brownfield-maintenance | Onboarding legacy code, bugs, small changes, features on legacy modules, upgrades/themes |
| `speckit-flow-jira-support` | jira-support | Jira tickets from intake and triage through handling, commenting and closing the ticket |
| `speckit-flow-full-governed` | full-governed | Full governance with 22 extensions for a feature, with a quality gate before merge |
| `speckit-flow-orchestrator` | full-governed | Detects the project/request type and routes to a flow agent or role agent |

Each step in a flow states the skill, the responsible role and the gate that needs user approval. `validate-bundle.ps1` ensures a flow agent only calls skills belonging to extensions in its profile.

### Installation by profile

| Profile | Agents installed |
|---|---|
| lean-delivery, new-project, brownfield-maintenance, jira-support | The profile's flow agent + 9 role agents |
| full-governed | Orchestrator + all 5 flow agents + 9 role agents |

### Orchestrator routing rules

In each session, the orchestrator runs `.specify/full-speckit/env_check.py --probe` before routing. If there is no git repository, or there is a plugin Write/Edit hook that may hang, it stops and tells the user.

Small, clear requests (a few files, a static/demo page, a PoC, no Jira, no contract change, no migration) take the **shortcut**: handed straight to `speckit-flow-lean-delivery`, with no routing log entry. All other requests go through the table below in order, stopping at the first matching rule; if the signals conflict, ask the user.

| # | Condition | Route to |
|---|---|---|
| 1 | The request belongs to a single role only | The corresponding role agent |
| 2 | Questions about status/priority/conflicts across multiple features | The orchestrator runs `speckit-orchestrator-*` itself |
| 3 | Has a Jira key or talks about a Jira ticket | `speckit-flow-jira-support` |
| 4 | Has business code, no constitution/`specs/` yet | `speckit-flow-brownfield-maintenance` (onboarding) |
| 5 | Has code; bug, upgrade, migration, theme | `speckit-flow-brownfield-maintenance` |
| 6 | PoC/spike, or classify yields tinyspec | `speckit-flow-lean-delivery` |
| 7 | New feature, Jira configured | `speckit-flow-full-governed` |
| 8 | New feature, no Jira | `speckit-flow-new-project` |

The routing decision is written to `.specify/memory/routing-log.md` once at the end (except for the shortcut). The orchestrator runs at tier `medium` because it only routes; the flow agents it calls keep their own tiers.

### Autonomous mode

Hand the orchestrator a complete assignment ("finish feature 002 up to a draft PR") together with an authorization in the prompt or in `.specify/memory/autonomy.md`. The orchestrator plans in stages, decides on its own at the authorized gates, records every decision in `.specify/memory/autonomy-log.md`, marks assumptions with `[ASSUMPTION]` in the spec, keeps all verify/QA/security steps and submits an acceptance report.

It never approves on its own: merging into the main branch, deploying, migrations/operations on real data, sending scope/estimates to the customer, security exceptions that block a merge, changing the constitution, deleting data/files outside scope. Step-by-step guide: chapter 12 of `docs/Full-Speckit-Beginner-Guide.docx` (Vietnamese version: `docs/Huong-dan-nguoi-moi-Full-Speckit.docx`).

## Role agents

| Agent | Role |
|---|---|
| `speckit-role-pm` | PM - Project Manager |
| `speckit-role-po-ba` | PO/BA - Product Owner / Business Analyst |
| `speckit-role-sa` | SA - Solution Architect |
| `speckit-role-be` | BE - Backend Developer |
| `speckit-role-fe` | FE - Frontend Developer |
| `speckit-role-fs` | FS - Full-Stack Developer |
| `speckit-role-qc` | QC - Tester |
| `speckit-role-do` | DO - DevOps |
| `speckit-role-sp` | SP - Ticket Support |

BE, FE and FS share the same skill set; they differ in task scope (layer labels in `tasks.md`) and technical checklist. DO may only `implement` infrastructure/CI/IaC tasks.

### Allowed skill matrix

Legend: ● allowed. Skills from extensions not included in the installed profile are reported by the agent as `SKIPPED`.

| Skill | PM | PO/BA | SA | BE/FE/FS | QC | DO | SP |
|---|:-:|:-:|:-:|:-:|:-:|:-:|:-:|
| doctor-check | ● | | | | | ● | |
| constitution | ● | | ● | | | | |
| roadmap-write, roadmap-sync, roadmap-debrief | ● | | | | | | |
| roadmap-brief | | ● | ● | ● | | | |
| scope-estimate | ● | | ● | | | | |
| scope-budget | ● | | | | | | |
| scope-compare, scope-creep | ● | ● | | | | | |
| orchestrator-status, -conflicts, -sync | ● | | | | | | |
| orchestrator-next | ● | | | ● | | | |
| specify, clarify | | ● | | | | | |
| checklist | | ● | | | ● | | |
| refine-update | | ● | | | | | |
| refine-diff | | ● | ● | | | | |
| refine-propagate | | | ● | | | | |
| refine-status | ● | ● | | | | | ● |
| discovery-feasibility | | ● | ● | | | | |
| discovery-techselect, -poc | | | ● | | | | |
| discovery-decision | | | ● | | | ● | |
| discovery-codebase | | | ● | | | | ● |
| discovery-codebase-api-imp | | | ● | ● | | | ● |
| arch-scenario-generate/-reverse | | ● | ● | | | | |
| arch-physical-generate/-reverse | | | ● | | | ● | |
| remaining arch-* (logical, process, development, full) | | | ● | | | | |
| brownfield-scan, -bootstrap, -validate, -migrate | | | ● | | | | |
| plan, tasks | | | ● | | | | |
| analyze | | | ● | | ● | | |
| implement | | | | ● | | ● (infrastructure) | |
| converge | | | | ● | | | |
| tinyspec-classify | | ● | ● | ● | | | ● |
| tinyspec-tinyspec, tinyspec-implement | | | | ● | | | ● |
| bugfix-report, bugfix-verify | | | | ● | ● | | ● |
| bugfix-patch | | | | ● | | | ● |
| bug-assess | | | ● | ● | ● | | ● |
| bug-fix | | | | ● | | | ● |
| bug-test | | | | ● | ● | | ● |
| assess-intake, -research, -define, -shape, -decide | | ● | | | | | |
| verify-run | | | | ● | ● | ● | ● |
| qa-run | | | | | ● | | ● |
| ripple-scan, ripple-check | | | | ● | ● | | ● |
| ripple-resolve | | | | ● | | | |
| security-review-init, -plan, -tasks, -followup, -apply, -export | | | ● | | | | |
| security-review-audit | | | ● | | | ● | |
| security-review-branch | | | | ● | ● | ● | |
| security-review-staged | | | | ● | | ● | ● |
| ci-guard-check, ci-guard-drift | | | | | ● | ● | |
| ci-guard-report | ● | | | | ● | ● | |
| ci-guard-gate | | | ● | | | ● | |
| ci-guard-badge | ● | | | | | ● | |
| pr-bridge-generate | | | | ● | | ● | ● |
| pr-bridge-summary | | | | ● | | | ● |
| pr-bridge-checklist | | | | | ● | | |
| jira-discover-fields, jira-specstoissues | ● | | | | | | |
| jira-sync-status | ● | | | | | | ● |
| github-issues-import, github-issues-sync | | ● | | | | | ● |
| github-issues-link | ● | | | | | | ● |
| github-taskstoissues | ● | | | | | | |
| token-analyzer-baseline | | | | | | ● | |
| token-analyzer-compare, token-analyzer-report | ● | | | | | ● | |

Skill permissions are enforced at the agent-instruction level: the agent refuses requests outside its permissions and points to the responsible role. Model/effort, write/read scope, MCP/tools and cost are controlled by the [harness](HARNESS.en.md), enforced natively wherever the agent CLI supports it.

## Usage

| Agent CLI | Run an agent as the entry point | Call a role/flow from a running session |
|---|---|---|
| Claude Code | `claude --agent speckit-flow-orchestrator` | "Use agent speckit-role-sa to review the plan" |
| GitHub Copilot | Select the agent in the agent picker | Subagent or `@`/picker depending on the client |
| Codex | Trust the project, then ask "spawn agent speckit-flow-orchestrator" | "spawn agent speckit-role-qc to run QA on feature 003" |

Limits to be aware of:

- Claude Code does not let a subagent create subagents. The orchestrator and flow agents should run on the main thread (`claude --agent ...`). When running as a subagent, a flow agent performs the steps itself with the permissions of the responsible role instead of delegating further.
- Claude Code only runs an agent's harness hooks when the project folder has been trusted: open the project in interactive mode once and accept the trust dialog. Do not run flow/role agents with `claude -p --agent ...`: a `-p` session does not count as trusted, and the hooks are skipped without any error (even when `failClosed` is on). Details: [HARNESS.en.md](HARNESS.en.md#when-the-harness-takes-effect-claude-code).
- Codex only spawns subagents when explicitly asked and only loads `.codex/agents/` for trusted projects.

## Installing, updating and customizing

- The installer installs agents by default; skip with `-SkipAgents` (PowerShell) or `--skip-agents` (`install.sh`).
- Agents are rendered together with the harness; customize tiers and policies in `.specify/harness/overrides.json` ([HARNESS.en.md](HARNESS.en.md)).
- Install/update agents only: `.\agents\install-agents.ps1 -TargetPath <project> -Profile <profile> -Integration <agent>` or `python3 agents/install_agents.py --target <project> --profile <profile> --integration <agent>`.
- Generated agent files carry the marker `Managed by Full Speckit <version>` and are overwritten on reinstall. Files with the same name without this marker are left untouched. To customize, copy to a different name.
- Changing profile or integration does not delete old agents automatically; delete them by hand if unused.
