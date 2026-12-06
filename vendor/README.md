# Vendored extensions

Patched copies of upstream Spec Kit extensions whose manifests are rejected by Spec Kit CLI 1.4.5.
`extensions.lock.json` points to them through the `source` field; `ref`/`repository` record the upstream origin.
`install.ps1` / `install.sh` install from here instead of cloning; `upgrade-bundle.ps1` skips them.

| Extension | Upstream | Patch |
|---|---|---|
| verify | ismaelJimenez/spec-kit-verify v1.0.3 | script names `load-config.sh/.ps1` -> `load-config-bash` / `load-config-powershell` (extension.yml only) |
| pr-bridge | Quratulain-bilal/spec-kit-pr-bridge- v1.0.0 | commands `speckit.pr.*` -> `speckit.pr-bridge.*` (manifest, command files, docs) |
| ci-guard | Quratulain-bilal/spec-kit-ci-guard v1.0.0 | commands `speckit.ci.*` -> `speckit.ci-guard.*` (manifest, command files, docs) |
| token-analyzer | coderandhiker/spec-kit-token-analyzer v0.1.0 | removed nested per-name `scripts:` frontmatter from command files (bodies already call scripts by path) |

Remove an entry's `source` (and its folder) once upstream ships a CLI 1.4.5-compatible release.

## Offline mirrors

`vendor/mirror/extensions/<id>` holds unmodified snapshots (no `.git`) of every non-patched extension at its pinned tag,
referenced by the `mirror` field in `extensions.lock.json`. Installers prefer `source` → `mirror` → `git clone`;
`install.ps1 -Offline` / `install.sh --offline` forbid the clone fallback. When `upgrade-bundle.ps1` bumps an
extension, refresh its mirror (re-clone the new tag and delete `.git`).
## Online-only extensions

`doctor` and `orchestrator` are **not** mirrored: their upstream repositories ship no license text, so they
cannot be redistributed. They carry `onlineOnly` in `extensions.lock.json` and installers clone their pinned
tag. `install.ps1 -Offline` / `install.sh --offline` skip them with a warning, and `checks/validate-install.*`
reports them as warnings rather than failures. If upstream adds a license, delete `onlineOnly`, add a
`mirror` entry and run `build-offline-bundle.* --refresh-mirrors` / `-RefreshMirrors`.
