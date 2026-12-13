# Changelog

All notable changes to Full Speckit. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/)
and the project uses [Semantic Versioning](https://semver.org/) (see [docs/MAINTAINER.en.md](docs/MAINTAINER.en.md)).

## [Unreleased]

## [4.1.0] - 2026-12-13

### Action required

- **Maintainers: rebuild both offline payloads** (`build-offline-bundle.ps1`, `bash build-offline-bundle.sh`).
  `SHA256SUMS.txt` now covers the CPython tree, and the new `bootstrap.*` refuses a payload whose
  sums do not list `python/`.
- **Agents may be blocked where they were not before.** The harness now protects `.git/`, git hooks,
  `.claude/commands/`, `.claude/hooks/`, `.vscode/*.json` and `.envrc` for every agent, and CI
  pipelines (`.github/workflows/`, `.gitlab-ci.yml`, ...) for the BE, FE, FS and SP roles. A missing
  or corrupt `.specify/harness/effective.json` now blocks Full Speckit agents' tools: rerun the
  installer to restore it. Adjust with `.specify/harness/overrides.json` if a team needs otherwise.

### Security

- Offline payload: every file, CPython included, is checked against `SHA256SUMS.txt` before
  anything from the payload runs; unlisted files and links that leave their folder are refused.
- Wheels are pinned with hashes in `requirements/offline-*.txt` and downloaded with
  `--require-hashes`; online bootstraps use the same files as constraints. The Windows uv and CPython
  downloads are checked against their published SHA-256 files.
- Extensions are pinned to a commit (`commit` in `extensions.lock.json`) and vendored or mirrored
  copies to a tree hash (`contentSha256`), verified before they are installed; `upgrade-bundle.ps1`
  no longer follows a catalog "repository moved" notice unless `-AcceptRepositoryMove <id>` is given.
- Release zips contain only files tracked by git (plus the payload); the builders refuse a dirty tree.
- Harness hook: blocks writes through `sh -c`/`bash -c`/`pwsh -Command`, `eval`, `cd`,
  `sudo`/`env`/`xargs`, `cp -t`, `git checkout/restore`, `tar -C`, `unzip -d`, `curl -o`,
  `find -delete`, `perl -i`, `rsync` and globs; for agents with a write scope, targets it cannot
  resolve are blocked. Path checks are case-insensitive on macOS and Windows. Denied MCP servers are
  also matched under prefixed names. More secret files are unreadable (SSH keys, cloud CLI
  credentials, `.npmrc`, `.netrc`, keystores, `*.tfvars`, kubeconfig).
- `run-hook.sh`: a hook that crashes without a verdict blocks the tool under fail-closed.
- `ops.py intake`: redacts prefixed keys (`DB_PASSWORD`), quoted values, private key blocks, Azure,
  Google, Stripe, GitLab, npm and Slack credentials; redacts before truncating; never builds file or
  branch names from unredacted text.
- `fleet.py scan` runs the bundle's `trace.py`, never the scanned project's copy, with a timeout.
- The customer CI template runs `trace.py` from the base branch, passes `base_ref` through `env:`
  and pins actions by commit.
- The Jira token file is readable only by the current user.

### Added

- `uninstall.sh` / `uninstall.ps1`: remove the machine setup, and with `--project` / `-ProjectPath`
  the Full Speckit files of a project (team settings and specs are kept).
- Install log at `.specify/full-speckit/install.log` (git-ignored) and a "rerun to resume" message
  when an install stops.
- Agents get a "skip these steps" note for skills whose extension is not installed (for example
  `doctor` and `orchestrator` after an offline install), instead of failing at the first step.
- `run_workflow.py cleanup` removes merged, finished run worktrees and branches;
  `run_workflow.py run --include PATH` copies an uncommitted file into the worktree.
- Build options: `--allow-dirty` / `-AllowDirty`, `--refresh-requirements` / `-RefreshRequirements`,
  `--skip-validate`.
- CI: unit tests on Linux, macOS and Windows (Python 3.8 and 3.12), bundle validation, and install
  end-to-end runs for two profiles × two agents on each OS; actions pinned by commit, with Dependabot.

### Fixed

- `upgrade-bundle.ps1 -Apply` always failed and rolled back (wrong arguments to the manifest update);
  an interrupted apply now restores the backup.
- `install.sh --dry-run` created the target folder, deleted the roadmap extension's nested
  `.specify` and overwrote `roadmap-config.yml`; the config is now only copied when missing or with
  `--force`.
- "Already installed" checks compared versions with an unanchored pattern (`1.0.1` matched `1.0.10`);
  an extension whose command files are missing is reinstalled.
- `install.sh` reports a missing option value or an unknown profile id clearly; the temporary bundle
  copy for offline installs is removed.
- `run_workflow.py` only repairs the runs it drove (another terminal's run is left alone) and checks
  for `specify` before creating a worktree.
- `trace.py`: non-ASCII paths, a `--base` that cannot be diffed is an error under `--strict`, usage
  errors exit with 2.
- `fleet.py` orders pre-releases correctly (`4.0.0-rc1` < `4.0.0`).
- `install_agents.py` validates the types in `overrides.json`, writes files atomically and keeps
  Windows `hookPython` paths intact.

### Documentation

- Linux is online-only (no offline payload); release procedure, lock fields and new build options in
  the maintainer guide; harness limits (worktrees share `.git`, interpreter inline code).

## [4.0.0] - 2026-12-06

- First public release: offline installer for Windows and macOS, five profiles, three agent
  integrations, the gated `full-speckit-delivery` workflow, the agent harness, traceability and
  lifecycle tools.
