# Workflow `full-speckit-delivery`

**English** | [Tiếng Việt](WORKFLOW.md)

A native Spec Kit workflow (CLI 1.4.5 or later) that takes a feature from spec to delivery. The Spec Kit engine runs each step, calls the agent's CLI in non-interactive mode and **stops at gates for human review**. A gate is an engine step, so the agent cannot get past it on its own, as it could when a gate is only written in a prompt.

The workflow and the flow agents complement each other:

| | Workflow `full-speckit-delivery` | Flow agent (`speckit-flow-<profile>`) |
|---|---|---|
| Who orchestrates | The Spec Kit engine, a fixed sequence of steps | The agent, adapting to the situation |
| Gate | Mandatory, approved with a verdict | The agent asks in the conversation |
| Suited to | Standard features that need a repeatable process with evidence | Ambiguous work, brownfield, bugs, work that needs a lot of back-and-forth |
| External actions (Jira, GitHub, PR) | Not performed | Performed after the user approves |

## Installed components

The installer (`install.ps1`, `install.sh`) installs the profile's bundle from `bundles/<profile>/` after installing the extensions:

| Component | Contents |
|---|---|
| Workflow `full-speckit-delivery` 1.1.0 | The steps and gates below (the starter's `workflows/` folder) |
| Overlay `full-speckit-profile` | Inserts the profile's extension commands before the slots (`bundles/<profile>/overlays/`) |
| Preset `full-speckit-governance` 1.0.0 | Adds requirement traceability, Definition of Ready, quality gate and Definition of Done to the spec/plan/tasks templates (every profile except `lean-delivery`) |
| Workflows `bugfix`, `assess` | Ship with the Spec Kit CLI, installed via `specify bundle install --offline` |

Skip with `-SkipWorkflows` / `--skip-workflows`. Re-check with `checks/validate-install.ps1` or `checks/validate-install.sh`.

## Steps

```text
specify → check-spec → [post-specify] → gate review-spec
→ plan → check-plan → [post-plan] → gate review-plan
→ tasks → analyze → check-tasks → [post-tasks] → gate review-tasks
→ implement → check-implement → [post-implement] → gate review-quality
→ [delivery]
```

- `[...]` is a slot. An empty slot is skipped (status `skipped`).
- `check-*` is a shell step that runs `check_artifacts.py`: it stops the run if the agent did not produce `spec.md`, `plan.md`, `tasks.md`, or has not marked any task as done. Reason: the engine only looks at the exit code, and an agent that was denied permissions still exits 0. This step needs Python 3.8+ (`python3`, `py -3` or `python`).

Overlay steps inserted per profile:

| Profile | Before `post-specify` | Before `post-plan` | Before `post-tasks` | Before `post-implement` | Before `delivery` |
|---|---|---|---|---|---|
| `lean-delivery` | | | | verify, QA | PR description |
| `new-project` | scope estimate | security review plan | security review tasks, ci-guard check | verify, QA, security review branch | PR description, ci-guard report |
| `brownfield-maintenance`, `jira-support`, `full-governed` | scope estimate | security review plan | security review tasks, ci-guard check | verify, QA, ripple scan, security review branch | PR description, ci-guard report |

See the actual list of steps after the overlays are applied:

```powershell
specify workflow resolve full-speckit-delivery
```

## Running (recommended): through the harness

Each step calls the agent's CLI in non-interactive mode, so **nobody is there to approve permissions**. The launcher `.specify/harness/run_workflow.py` takes care of granting the right level of permissions and of isolation:

- creates a **separate git worktree and branch** (`speckit/<name>-<timestamp>`, in `../<project>-worktrees/`), so your working checkout is not touched;
- loads the **harness policy** into the agent's CLI: Claude Code uses the harness hooks and workflow-specific settings, Codex runs in the `workspace-write` sandbox, Copilot has `--yolo` turned off and may only write files and run shell commands inside the working directory;
- blocks dangerous commands (`git push`, `git reset --hard`...) and writes outside the project;
- supplies stdin as an empty pipe so that gates always stop in the `paused` state.

A worktree only contains committed files, so **commit the files Full Speckit generated** (`.specify/`, the agent/skill folders) before the first run. The launcher tells you clearly if anything is missing.

```powershell
py -3 .specify\harness\run_workflow.py run "Feature description"
```

```bash
python3 .specify/harness/run_workflow.py run "Feature description"
```

Options: `--name <short-name>` sets the branch name, `--in-place` runs directly in the current checkout, `--interactive` approves gates right in the terminal, `--dry-run` only prints the commands that would run, `-i KEY=VALUE` passes extra input. `--include <path>` copies an uncommitted project file (such as an intake report) into the worktree.

The `integration` input defaults to `auto`, which uses the agent installed for the project. The agent's CLI (`claude`, `codex` or `copilot`) must be on PATH and logged in. The policy (worktree, network, blocked commands) is configured in the harness's `workflowRuns`: see [HARNESS.en.md](HARNESS.en.md#6-workflows-run-under-the-harness).

## Gates and resume

The run stops at each gate with status `paused` and prints the `run_id`. Review the artifacts **in the worktree** (the path is printed), then continue. The launcher finds the worktree that holds the run by itself:

```powershell
py -3 .specify\harness\run_workflow.py resume <run_id> --approve review-spec
py -3 .specify\harness\run_workflow.py resume <run_id> --reject review-plan
```

Check the status: `specify workflow status` in the worktree folder.

Each `resume` continues to the next gate and stops there. Verdicts for gates already passed do not need to be passed again.

| Gate | Verdict input | What to review |
|---|---|---|
| `review-spec` | `review_spec_verdict` | `spec.md`: requirements, acceptance scenarios, Definition of Ready |
| `review-plan` | `review_plan_verdict` | `plan.md` and the post-plan review results |
| `review-tasks` | `review_tasks_verdict` | `tasks.md` and the analyze report; resolve CRITICAL findings first |
| `review-quality` | `review_quality_verdict` | Verify, QA and security evidence before preparing delivery |

`reject` ends the run for good (`aborted`); fix the artifacts and start a new run.

When a step fails (for example `check-spec` reports that `spec.md` is missing), the run is in the `failed` state. Fix the cause (permissions, hook, agent error), then `run_workflow.py resume <run_id>` to rerun from that step.

When done: push the branch and open a PR from the worktree (the agent is not allowed to `git push`), then `git worktree remove <path>`. To discard the result: `git worktree remove --force <path>` and `git branch -D <branch>`.

`python3 .specify/harness/run_workflow.py cleanup` removes the run worktrees and branches that are merged into the current branch and hold no uncommitted change or unfinished run; it lists the others and why they were kept (`--dry-run` to preview, `--force` to remove them anyway).

## Running manually (without the launcher)

Use this when you need to run `specify workflow` directly, for example in CI that already has its own container. Print the policy's environment variables and set them in the terminal session:

```powershell
py -3 .specify\harness\run_workflow.py env | Invoke-Expression
'' | specify workflow run full-speckit-delivery -i spec="Feature description"
'' | specify workflow resume <run_id> -i review_spec_verdict=approve
```

```bash
eval "$(python3 .specify/harness/run_workflow.py env)"
echo | specify workflow run full-speckit-delivery -i spec="Feature description"
echo | specify workflow resume <run_id> -i review_spec_verdict=approve
```

Without the harness (installed with `-SkipAgents`), set the variables yourself, only in the terminal session that runs the workflow:

| Agent | Spec Kit default | Minimum setup |
|---|---|---|
| Claude Code | `claude -p`, permissions cannot be approved | `SPECKIT_INTEGRATION_CLAUDE_EXTRA_ARGS="--permission-mode acceptEdits --allowedTools PowerShell"` (macOS/Linux: `Bash`) |
| Codex | `codex exec`, Codex's default sandbox | `SPECKIT_INTEGRATION_CODEX_EXTRA_ARGS="--sandbox workspace-write"` |
| GitHub Copilot | `copilot -p --yolo`, **full permissions** | `SPECKIT_COPILOT_ALLOW_ALL_TOOLS=0` and `SPECKIT_INTEGRATION_COPILOT_EXTRA_ARGS="--allow-tool=write --allow-tool=shell"` |

Notes:

- Claude Code only accepts the plain `PowerShell` rule (any PowerShell command). Prefix rules such as `PowerShell(.specify/scripts/powershell/*)` do not match a script invocation `& ...ps1`.
- User-level hooks or plugins of the agent CLI still run unless `--setting-sources project,local` is set (the launcher already adds this flag for Claude Code).

> **Important:** a gate treats EOF on stdin as **reject**, and on Windows `NUL` reports itself as a terminal. So running with stdin set to `NUL` or `/dev/null` (background jobs, Task Scheduler, some CI runners) makes gates reject automatically and the run ends up `aborted`. Always use an empty pipe; the launcher already does this.

## Project customization

The profile overlay only inserts steps; it does not fill slots. A project can add its own overlay to fill slots or replace steps, with a different priority:

```yaml
# .specify/workflows/overlays/full-speckit-delivery/project.yml
id: "project"
extends: "full-speckit-delivery"
priority: 20
enabled: true
edits:
  - replace: delivery
    step:
      id: delivery
      command: speckit.github.pr
      integration: "{{ inputs.integration }}"
```

```powershell
specify workflow overlay add .\project-overlay.yml --priority 20
specify workflow resolve full-speckit-delivery
```

Do not edit `.specify/workflows/full-speckit-delivery/` or the `full-speckit-profile` overlay directly: the installer overwrites them on reinstall.

## Troubleshooting

| Symptom | Cause / fix |
|---|---|
| `check-spec` reports that `.specify/feature.json` or `spec.md` is missing | The agent was denied permissions or blocked by a hook. Read the output of the `specify` step; if running manually, use the launcher or `run_workflow.py env`, then `resume` |
| A gate is `reject`ed although nobody chose it, run `aborted` | stdin is `NUL`/`/dev/null` or closed; rerun with an empty pipe (`'' \|` or `echo \|`) |
| `Workflow 'full-speckit-delivery' not found` | Installed with `-SkipWorkflows` or an old version; rerun the installer |
| An extension step reports that the command does not exist | The overlay belongs to a different profile than the one installed; rerun the installer with the correct `-Profile` |
| `Workflow failed: [WinError 5] Access is denied ... state.json` | The Spec Kit engine could not write its state because Windows temporarily locked the file (antivirus scanning a freshly written file), and it does not retry. The launcher repairs the run itself: if the engine had finished, it takes the state from `log.jsonl`, otherwise it marks the run `failed`. Then run `resume <run_id>` to rerun from the last saved step. When running `specify` directly, the run gets stuck in `running`; in that case use the launcher to `resume` |
| The launcher reports `not committed yet` | The worktree only has committed files: commit `.specify/` and the agent/skill folders, or use `--in-place` |
| Every Claude tool is blocked with a harness error | The `full-governed` profile runs failClosed: the hook could not start (Git Bash missing on Windows, or Python missing). Install Git for Windows/Python, or set `runtime.failClosedProfiles: []` in overrides and reinstall the agents |
| The `implement` step fails when installing packages | `workflowRuns.allowNetwork` is `false`, or the worktree does not have its dependencies yet: install dependencies in the worktree first, or enable the network |
| Gate `review-spec` appears without a spec | Workflow 1.0.0 has no `check-*` steps; reinstall to move to 1.1.0 |
