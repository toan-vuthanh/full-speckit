# Maintaining and releasing the bundle

**English** | [Tiếng Việt](MAINTAINER.md)

## Version policy

- The bundle uses Semantic Versioning.
- Patch: script or documentation fixes, no change in profile behavior.
- Minor: adds an extension/profile or makes a non-breaking hook change.
- Major: changes the process, the config structure or the CLI requirements.

## Extension upgrade process

Use `upgrade-bundle.ps1` in the bundle's root folder (requires `git` and network):

1. Check without writing anything: `.\upgrade-bundle.ps1`. The script reads the new tags of the Spec Kit CLI and of each extension, then reports a status:
   `upgrade` (safe), `breaking` (drops a skill that agents/harness still call), `major` (major change, or minor change when major = 0), `blocked`, `held`.
2. Review the changelog, license, file/network access and new hooks of `major`/`breaking` releases.
3. Apply the safe releases: `.\upgrade-bundle.ps1 -Apply` (can be limited with `-Only core,bugfix`).
   The script backs up `extensions.lock.json`, `prerequisites.lock.json`, `bundle.yml`, `bundles/*/bundle.yml`, `VERSION`, `README*.md`, `THIRD_PARTY_NOTICES.md`, `docs/*.md`, `docs/*.docx` into the system temp folder (`speckit-upgrade-backup/<yyyyMMdd-HHmmss>-<id>/`, outside the bundle), re-snapshots the changed mirrors, writes the new pins (tag, `commit`, `contentSha256`), updates the Spec Kit version in the documentation (including the `.docx` file) and then runs `checks/validate-bundle.ps1`. If anything fails, or the run is interrupted, the files are restored from the backup.
   When the catalog says an extension's repository moved, the script only reports it; pass `-AcceptRepositoryMove <id>` after checking the new owner.
4. A `major` release needs an explicit flag: `-AllowMajor`; a `breaking` release needs `-AllowBreaking`; one that is both major and breaking needs both.
   Example: `.\upgrade-bundle.ps1 -Only core -Apply -AllowMajor`. Then update agents/harness according to the "Agents/flows/harness follow-up" section the script prints.
5. When you only need to reread the skill list of the current pins: `.\upgrade-bundle.ps1 -RefreshSkills`.
6. Install the bundle into a sandbox project with `install.ps1 -Force`, run `checks/validate-install.ps1`, a greenfield scenario, a brownfield scenario, a Jira scenario and one `specify workflow run full-speckit-delivery`.
7. Compare the token report and quality findings against the baseline.
8. The bundle version is bumped automatically by the script (major when the CLI requirement changes, minor otherwise); use `-BundleVersion` to override. When the Spec Kit CLI version changed, rebuild the payloads with `-RefreshRequirements` / `--refresh-requirements` (this regenerates `requirements/offline-*.txt`). Then follow the release procedure below.

### What the lock pins

Each non-bundled entry in `extensions.lock.json` has a tag (`ref`) and the `commit` that tag pointed to; installers and builders refuse a clone whose HEAD differs (tags can be moved). Entries with `source` or `mirror` also have `contentSha256`, a hash of the folder's files (CRLF counted as LF, `.git`/`__pycache__`/`.DS_Store` skipped; `lib/tree_hash.py`, `Get-TreeSha256` in `lib/manifest.ps1`). `checks/validate-bundle.ps1` recomputes it for every vendored and mirrored folder. After editing a patched extension under `vendor/extensions/`, update its hash with `python lib/tree_hash.py vendor/extensions/<id>`.

The installer's minimum Spec Kit version comes from `specifyCli.minimumVersion` in `prerequisites.lock.json`; it is not hard-coded in the scripts.

## Workflow, overlay and preset

- Each profile has a native bundle `bundles/<profile>/bundle.yml`: the profile's extensions, the `full-speckit-governance` preset (except `lean-delivery`), the `full-speckit-delivery` workflow and the workflows that ship with the CLI (`bugfix`, `assess`). The overlay `bundles/<profile>/overlays/` inserts extension commands before the workflow's slots.
- When you change `workflows/full-speckit-delivery/` (including `check_artifacts.py`) or the preset, bump the version in `workflow.yml`/`preset.yml` **and** the corresponding pin in all 5 `bundles/*/bundle.yml`. The installer compares the pins with the project's registry to decide whether to reinstall.
- The bundle install logic lives in three places; keep them in sync: `Install-ProfileBundle` in `install.ps1`, `lib/profile_bundle.py` (`install.sh`, `checks/validate-install.sh`) and the bundle section in `checks/validate-install.ps1`.
- `checks/validate-bundle.ps1` checks: the id/version of each bundle, extensions match the profile and the lock, the preset/workflow exist with the right version, every command that the workflow and overlays call belongs to core or to an extension of the **same profile**, overlays only point to steps that exist and have no duplicate ids. Workflows that ship with the CLI are checked when the Spec Kit CLI's `core_pack` is found via `uv tool dir`.
- Before releasing, do a trial `run_workflow.py run` on a sandbox project following [WORKFLOW.en.md](WORKFLOW.en.md), at least up to the `review-spec` gate, with each integration that needs to be supported.
- The launcher `harness/run_workflow.py` builds the flags for the agent's CLI (`SPECKIT_INTEGRATION_*_EXTRA_ARGS`). When upgrading Spec Kit, Claude Code, Codex or Copilot CLI, check that the flags `--settings`/`--setting-sources`, `--sandbox`, `--allow-tool`/`--deny-tool` and the variable `SPECKIT_COPILOT_ALLOW_ALL_TOOLS` still take effect.

## Fleet and lifecycle tools

- `tools/trace.py`, `tools/ops.py`, `tools/env_check.py` are copied by the installer into the project's `.specify/full-speckit/`, together with the stamp `install.json`. `tools/templates/project-memory.md` is only copied when the project has no memory yet. When you change these tools, run `python -m unittest discover -s tests`.
- After releasing a new version, run `python tools/fleet.py scan <projects folder>` to find out which projects still have an old version, then `python tools/fleet.py upgrade <project>` (add `--dry-run` to see the commands first). Details: [LIFECYCLE.en.md](LIFECYCLE.en.md#5-fleet-maintainer).

## Release procedure

Releases are built only from a clean, committed checkout: both builders stage the files that git
tracks (plus `vendor/offline*`), so untracked or ignored files such as `.env` never reach a zip.

1. Update `VERSION`, `CHANGELOG.md` and, if pins changed, run `upgrade-bundle.ps1` as above.
2. Commit, then tag: `git tag -a v<version> -m "Full Speckit <version>"`.
3. On Windows: `.\build-offline-bundle.ps1` (or `-PackageOnly` when the payload pins did not change).
   On a Mac: `bash build-offline-bundle.sh` (or `--package-only`).
   Both refuse a dirty tree; `-AllowDirty` / `--allow-dirty` is for local trial builds only, never for a release.
4. Install each zip on a clean machine (`bootstrap.* --offline`), then run `checks/validate-install.*`.
5. Publish the zips with their `.sha256` files and the release notes from `CHANGELOG.md`.

Never put secret files, `.env`, tokens, `.upgrade-backup/` or customer data in the repository: what is committed is what ships.

## Offline bundle

- `vendor/mirror/extensions/` (committed): unmodified snapshots of the extensions that are not patched versions, referenced via `mirror` in `extensions.lock.json`. Exception: `doctor` and `orchestrator` have `onlineOnly` (upstream has no license file, so they cannot be redistributed); the installer always clones the tag, and an `--offline` install skips them with a warning. See [vendor/README.md](../vendor/README.md).
- `.\build-offline-bundle.ps1` (requires Internet): downloads the uv/Python/wheels pinned in the `offline` block of `prerequisites.lock.json` into `vendor/offline/` (gitignored), writes `SHA256SUMS.txt`, then packages the zip into `dist/`.
  `-RefreshMirrors` re-snapshots all mirrors; `-SkipZip` only builds the payload.
- `.\build-offline-bundle.ps1 -PackageOnly` (no network needed): checks that `vendor/offline` still matches `SHA256SUMS.txt`, runs `checks/validate-bundle.ps1`, then packages the existing payload as `dist/full-speckit-offline-<version>-win_amd64.zip` with a `.sha256` file. Use this when only scripts, documentation, agents or workflows changed, without changing the uv/Python/Spec Kit pins.
- The zip contains the files git tracks (plus refreshed mirrors and the payload), never `.git`, `dist`, `.upgrade-backup`, `.install-cache`, Python caches or `.DS_Store`. `SHA256SUMS.txt` covers the whole payload, the CPython tree included (`__pycache__` and `*.pdb` excepted).
- After `upgrade-bundle.ps1` bumps an extension's version: delete its mirror and run `build-offline-bundle.ps1` to snapshot the new tag.
- Changing `specifyCli.version` or `offline.*` requires rebuilding the zip.
- macOS: `bash build-offline-bundle.sh` (run on a Mac with Internet) downloads uv, standalone Python and wheels for both `arm64` and `x86_64` according to the `offlineMacos` block in `prerequisites.lock.json` into `vendor/offline-macos/` (gitignored), writes `SHA256SUMS.txt`, tries an offline install of `specify-cli`, then packages `dist/full-speckit-offline-<version>-macos-all.zip`. Options: `--arch arm64|x86_64`, `--refresh-mirrors`, `--skip-zip`, `--package-only` (no network needed), `--include-windows` (also includes the Windows payload in the zip).
- Building the Windows payload from Mac/Linux: `bash build-offline-bundle.sh --platform windows` (same `vendor/offline` layout as `build-offline-bundle.ps1`, produces `dist/full-speckit-offline-<version>-win_amd64.zip`). It then checks that the wheelhouse can resolve `specify-cli` offline for Windows.
- Wheels come from `requirements/offline-<platform>.txt` (committed, every pin with `--hash`), downloaded with `--require-hashes`. `--refresh-requirements` / `-RefreshRequirements` regenerates these files with `uv pip compile --python-platform --generate-hashes` (needed after a Spec Kit CLI bump; review the diff). The Windows uv and CPython archives are checked against their published SHA-256 files; on macOS `uv python install` checks CPython against the checksums built into uv.
- Linux has no offline payload: on Linux use the online install (`bootstrap.sh` without `--offline`).
- Each zip only contains its own platform's payload: the Windows zip excludes `vendor/offline-macos`, the macOS zip excludes `vendor/offline`.
