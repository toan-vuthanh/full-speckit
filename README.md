# Full Speckit Starter - Multi Agent

**English** | [Tiếng Việt](README.vi.md)

A ready-to-install distribution of [GitHub Spec Kit](https://github.com/github/spec-kit) for teams
that deliver software to many customers: one installer, **offline if needed**, for
**Claude Code, GitHub Copilot or Codex**, with gated workflows, role agents, guardrails and
requirement-to-commit traceability.

![Full Speckit demo: offline install, gated delivery of a sample feature, tests, traceability and drift detection](docs/assets/demo.svg)

<sub>Recorded from [`examples/run-demo.sh`](examples/run-demo.sh) on a real install (regenerate with
`python3 examples/record-demo.py`). The agent stages are replayed from the
[sample project](examples/room-booking/); every check shown is the real tool.</sub>

## Why

Spec Kit gives you the spec → plan → tasks → implement loop. Rolling it out across customer
projects needs more: pinned versions, an installer that works behind a firewall, the same
experience in every agent, review gates, guardrails on what agents may touch, and evidence for
auditors. Full Speckit packages that:

| | |
|---|---|
| **Offline install** | Pinned uv, CPython 3.12 and Spec Kit CLI wheels with SHA-256 checks; no PyPI, GitHub or Homebrew needed (Windows x64, macOS arm64 and x86_64). |
| **Three agents, one bundle** | Skills and agents go to `.claude/`, `.github/` or `.agents/` + `.codex/`; switch agents with `-SwitchIntegration`. |
| **Five profiles** | From `lean-delivery` (PoC, small changes) to `full-governed` (22 pinned extensions). |
| **Gated workflow** | `full-speckit-delivery`: specify → plan → tasks → analyze → implement, four human review gates and an artifact check after every agent step. |
| **15 agents with a harness** | A flow agent per profile, an orchestrator and 9 role agents (PM, PO/BA, solution architect, backend, frontend, full-stack, QC, DevOps, ticket support), with model tiers, turn limits, write scopes, tool and MCP blocking. |
| **Traceability and audit** | `trace.py` links FR → task → test → commit, fails CI on drift and exports an evidence bundle. |
| **Lifecycle** | Alert/log → redacted bug report → `bugfix` workflow; automated retros; `fleet.py` finds and upgrades outdated projects. |

## Quick start

**Windows** (installs missing Git, uv and Spec Kit through WinGet):

```powershell
.\bootstrap.ps1 -TargetPath C:\work\customer-project -Profile full-governed -Integration claude -Force
```

**macOS, offline** (from `full-speckit-offline-<version>-macos-all.zip`; needs only the Xcode Command Line Tools for Git):

```bash
bash bootstrap.sh --offline --target ~/work/customer-project --profile full-governed --integration claude --force
```

**Linux (online only) / any machine with Git, uv, Spec Kit 1.4.5+ and python3**. There is no
offline payload for Linux; the installer needs network access to github.com for the extensions:

```bash
bash install.sh --target ~/work/customer-project --profile full-governed --integration claude --force
```

Use `copilot` or `codex` instead of `claude`. Preview without changing anything with `-DryRun` /
`--dry-run`; list every option with `-Help` / `--help`. Offline releases are published as zips on
the Releases page (they are not committed).

If an install stops, fix the reported problem and rerun the same command: finished steps are
skipped. The output is kept in `.specify/full-speckit/install.log`. To remove Full Speckit, run
`bash uninstall.sh [--project DIR]` or `.\uninstall.ps1 [-ProjectPath DIR]` (`--help` lists what
is removed and what is kept).

Then deliver a feature through the gated workflow:

```bash
python3 .specify/harness/run_workflow.py run "Staff need to book meeting rooms without double bookings"
python3 .specify/harness/run_workflow.py resume <run-id> --approve review-spec
```

Each run gets its own git worktree and branch; the harness policy is applied to the agent CLI.

## See it end to end

[`examples/room-booking`](examples/room-booking/) is one feature delivered through the whole flow:
a spec with 6 requirements and 2 user stories, plan, research, data model, CLI contract, 15 tasks,
a standard-library Python implementation and 20 tests, all linked by requirement ID.

```bash
bash examples/run-demo.sh   # about a minute; needs git, python3 and the Spec Kit CLI
```

It installs the starter offline into a copy of the example, replays the delivery stage by stage
with the workflow's own checks, runs the tests, builds the traceability matrix and evidence, then
adds an unplanned requirement to show `trace.py check --strict` blocking it.

## Profiles

| Profile | Use it for |
|---|---|
| `lean-delivery` | PoCs and small changes |
| `new-project` | Greenfield projects that need architecture and governance |
| `brownfield-maintenance` | Taking over legacy code: maintenance, bug fixes, upgrades |
| `jira-support` | Work that starts and ends in Jira |
| `full-governed` | All 22 extensions; the recommended default for regulated customers |

## Agents

| Agent | Invoke skills as |
|---|---|
| Claude Code | `/speckit-specify`, `/speckit-plan`, `/speckit-doctor-check` |
| GitHub Copilot | `/speckit-specify`, `/speckit-plan`, or pick a `speckit-*` skill |
| Codex | `$speckit-specify`, `$speckit-plan`, `$speckit-doctor-check` |

Skills keep Spec Kit's `speckit-` namespace. Skip agents with `-SkipAgents` / `--skip-agents` and
workflows with `-SkipWorkflows` / `--skip-workflows`.

## Jira MCP (Windows)

```powershell
$env:JIRA_PERSONAL_TOKEN = Read-Host "Jira PAT" -AsSecureString |
  ForEach-Object { $p = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($_); try { [Runtime.InteropServices.Marshal]::PtrToStringBSTR($p) } finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($p) } }
.\bootstrap.ps1 -TargetPath C:\work\customer-project -Profile jira-support -Integration claude -Force `
  -ConfigureJira -JiraUrl https://jira.customer.example -JiraProjectKey PROJ
Remove-Item Env:JIRA_PERSONAL_TOKEN
```

The token is stored outside the repository in `~/.full-speckit/secrets/`. Existing MCP
registrations are kept unless you pass `-ReplaceMcpServer`.

## Validate

```powershell
.\checks\validate-bundle.ps1
.\checks\validate-install.ps1 -TargetPath C:\work\customer-project -Profile full-governed -Integration claude
```

```bash
bash checks/validate-install.sh ~/work/customer-project full-governed claude
python3 -m unittest discover -s tests
```

## Documentation

Detailed guides (each also available in Vietnamese):
[user guide](docs/GUIDE.en.md) · [multi-agent](docs/MULTI-AGENT.en.md) · [agents and permissions](docs/AGENTS.en.md) ·
[gated workflow](docs/WORKFLOW.en.md) · [harness](docs/HARNESS.en.md) · [traceability and operations](docs/LIFECYCLE.en.md) ·
[end-to-end usage](docs/USAGE.en.md) · [customer adoption](docs/CUSTOMER-ADOPTION.en.md) · [maintainer guide](docs/MAINTAINER.en.md)

Maintainers upgrade pins with `upgrade-bundle.ps1` (dry run by default, `-Apply` with backup and
automatic rollback; `-AllowMajor` / `-AllowBreaking` for riskier bumps) and build offline zips with
`build-offline-bundle.ps1` / `build-offline-bundle.sh`.

## Security

- Never commit tokens, passwords, `.env` files or secrets folders.
- Keep credentials out of `CLAUDE.md`, `AGENTS.md`, Copilot instructions and Agent Skills.
- Check each customer's AI, MCP, extension-license and data-residency policies before rollout.
- Report vulnerabilities privately as described in [SECURITY.md](SECURITY.md), not in a public issue.

## Contributing

Issues and pull requests are welcome in English or Vietnamese. See [CONTRIBUTING.md](CONTRIBUTING.md)
for the checks to run before opening a pull request.

## License

Full Speckit is released under the [MIT License](LICENSE). Bundled third-party components keep
their own licenses; see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). Two pinned extensions,
`doctor` and `orchestrator`, have no upstream license and are installed from their repositories
instead of being redistributed ([details](vendor/README.md)).

This project is not affiliated with or endorsed by GitHub, Anthropic or OpenAI.
