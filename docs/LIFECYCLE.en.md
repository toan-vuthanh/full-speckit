# Lifecycle after the spec: traceability, operations, lessons and fleet

**English** | [Tiếng Việt](LIFECYCLE.md)

Full Speckit also installs into each project the tools that close the SDLC loop:

| Component | Location in the project | Used for |
|---|---|---|
| `trace.py` | `.specify/full-speckit/` | Traceability requirement → task → test → commit, drift detection, evidence export |
| `ops.py` | `.specify/full-speckit/` | Turns alerts/logs/tickets into bug reports with secrets redacted and runs the `bugfix` workflow; writes the retro for a feature |
| `env_check.py` | `.specify/full-speckit/` | Checks the environment: the project has a git repository (missing is an error); the Python that Spec Kit uses has PyYAML; Write/Edit hooks of Claude Code plugins have a `timeout` above 60 seconds, or (`--probe`) do not finish within 3 seconds. The installer runs it after validation, the orchestrator runs it every session |
| Project memory | `.specify/memory/project-memory.md` | Decisions, conventions, common agent mistakes, lessons. Agents read it before working and append to it when the user agrees |
| Stamp | `.specify/full-speckit/install.json` | Installed version, profile and agent; the maintainer's `tools/fleet.py` reads this file |

Requires Python 3.8+. The examples below use `python`; on Windows you can replace it with `py -3`. Agents are not allowed to modify `.specify/full-speckit/` (policy `protect-agent-config`). The installer overwrites the tools on reinstall but does not overwrite the project memory.

## 1. Traceability and drift

### ID conventions

The `full-speckit-governance` preset and the agents' shared rules already require the following conventions:

| Where | Convention | Example |
|---|---|---|
| `spec.md` | Requirements have stable IDs | `- **FR-001**: ...`, `- **SC-001**: ...` (`NFR-###` is also accepted) |
| `tasks.md` | A task lists the IDs of the requirements it satisfies | `- [x] T012 [US1] Login API (FR-001, FR-003)` |
| Test | Write the requirement ID together with the feature number | `def test_login_rejects_empty():  # 001:FR-003` |
| Commit | Write the feature number and task ID | `001 T012: add login API` |

If the project has only one feature, a test that says `FR-003` is enough. With several features, use the form `001:FR-003` (`001/FR-003` and `001-FR-003` are also accepted), or put the feature number/name in the test file's path or contents.

### Commands

```powershell
python .specify/full-speckit/trace.py check                 # all features
python .specify/full-speckit/trace.py check --feature 001   # one feature
python .specify/full-speckit/trace.py build                 # .specify/trace/trace.json + <feature>.md tables
python .specify/full-speckit/trace.py evidence 001-login    # .specify/trace/evidence/001-login.md
```

| Rule | Level | Meaning |
|---|---|---|
| `requirement-uncovered` | error | An FR/NFR is not mentioned by any task |
| `unknown-requirement` | error | A task mentions an ID that is not in the spec |
| `requirement-untested` | warning (`--strict`: error) | The feature has completed tasks but an FR has no test that cites its ID |
| `tasks-stale` | warning | `spec.md` was committed after `tasks.md`: rerun tasks/analyze |
| `code-without-spec` | warning (`--strict`: error) | With `--base`: code changed relative to the base branch with no change in `specs/` |
| `spec-without-tests` | warning | With `--base`: `spec.md` changed but no test changed |
| `task-without-commit` | info | A task is done but no commit cites the task ID |
| `no-tasks`, `no-requirements` | info / warning | The feature is still at the spec stage, or the spec has no IDs yet |

`check` returns exit code 1 when there is an `error`. Flow agents run this command before the final gate.

The **evidence bundle** contains: the traceability table, the findings, every workflow run of the feature with the result of each gate (paused, approve, reject), and the list of artifacts. This file is used for audits or customer acceptance.

### Running in CI

Copy [ci/github/speckit-trace.yml](../ci/github/speckit-trace.yml) into the project's `.github/workflows/`. Every pull request then runs `trace.py check --base origin/<base branch> --strict` and attaches the evidence of the changed features as an artifact. Other CI systems (Azure DevOps, GitLab) use the same command, provided the checkout has enough history (`fetch-depth: 0`).

## 2. Project memory

`.specify/memory/project-memory.md` has four sections: **Architecture decisions** (`Quyết định kiến trúc`; one line per decision, pointing to an ADR in `docs/adr/`), **Conventions** (`Quy ước`), **Common agent mistakes** (`Lỗi agent hay mắc`), **Lessons** (`Bài học`).

- Every flow/role agent reads this file before writing a spec, making a plan, breaking down tasks or implementing.
- An agent proposes a lesson when the user corrects the same mistake a second time, when a gate is rejected, or when a new convention is agreed. A lesson is only written to the file when the user agrees; agents do not delete old lines.
- The team reviews it periodically: lessons that have stabilized are turned into rules in the constitution and removed from the memory.

**Codebase index (optional).** For a large codebase, register a code-graph or code-search MCP server for the agent CLI, then note in the **Conventions** (`Quy ước`) section when to use it, for example: "Use the `<name>` MCP to find symbols, callers and impact scope before grepping." That way `ripple`, `brownfield` and the implement step look things up faster and more accurately. The bundle does not preinstall any server, because the choice depends on the customer's data policy.

## 3. Feedback from operations

Alerts, error logs or support tickets are turned into a bug report and then go through the gated `bugfix` workflow (every profile has the `bug` extension and the `bugfix` workflow, unless installed with `-SkipWorkflows`):

```powershell
python .specify/full-speckit/ops.py intake .\alert.log --title "Login returns 500 after deploy" --source alert
Get-Content .\ticket.txt | python .specify/full-speckit/ops.py intake - --title "Cannot export report" --source ticket
```

- The result is written to `.specify/intake/<timestamp>-<slug>.md`, containing the title, source, a log excerpt (last 300 lines) and instructions for the agent doing the assessment.
- Before writing, the tool redacts: passwords/tokens/API keys, `Authorization` headers, JWTs, AWS keys, GitHub/Slack/OpenAI tokens, passwords in URLs, email addresses and long digit sequences such as card numbers. Redaction is pattern-based, so you still need to reread the bug report before committing it.
- The tool prints the command to run the `bugfix` workflow through the harness launcher (separate worktree, with a `review-assessment` gate before any code is changed). The command copies the report into the worktree (`--include`), so it does not need to be committed first; add `--run` to start it right away. Redaction runs on the whole input before it is cut to the last 300 lines, and the file and branch names are built from the redacted title.

Jira tickets still go through the `speckit-flow-jira-support` flow. `intake` is for sources without a built-in integration, such as monitoring-system alerts, logs or email.

## 4. Retro after each feature

```powershell
python .specify/full-speckit/ops.py retro 001
python .specify/full-speckit/ops.py retro 001 --save-lessons
```

The retro writes `.specify/retro/<feature>.md`, containing:

- **Metrics:** requirements with tests, tasks done, number of workflow runs, number of rejected gates, failed steps, duration of each agent step, tool usage count per agent (taken from the harness log).
- **Drift:** the findings of `trace.py check`.
- **Improvement proposals** based on rules. For example: an FR without tests → propose adding a testing rule to the constitution; a rejected gate → record the reason; an agent step over 15 minutes → propose splitting it up; a failed `check-*` step → review permissions.

`--save-lessons` appends the proposals to the **Lessons** (`Bài học`) section of the project memory. Proposals are only suggestions: people decide what becomes a rule.

## 5. Fleet (maintainer)

Run from the bundle with the version to be rolled out:

```powershell
python tools/fleet.py scan C:\working C:\customers --depth 3
python tools/fleet.py upgrade C:\working\customer-a C:\working\customer-b --offline
python tools/fleet.py upgrade C:\working\customer-a --dry-run
```

- **`scan`** lists projects that have a stamp, with version (`*` means older than the bundle), profile, agent, latest workflow run, number of trace errors and the keys customized in `overrides.json`. The command returns exit code 1 when a project is older than the bundle, so it can be run on a schedule.
- **`upgrade`** reruns the bundle's installer with the profile, agent and `-SkipAgents`/`-SkipWorkflows` flags recorded in the stamp, plus `-Force`. `overrides.json`, the project memory and the project's files are kept as they are. After upgrading, commit the changes in the project.

Projects installed from version 4.0.0 or earlier do not have a stamp yet. Reinstall once with `install.ps1`/`install.sh` so that `fleet` recognizes them.
