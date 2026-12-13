# Security policy

Full Speckit installs files into other people's repositories, edits coding-agent settings, registers
hooks and MCP servers, and stores tokens on disk. We treat bugs in those areas as security issues.

## Supported versions

Only the latest release line receives fixes.

| Version | Supported |
|---|---|
| 4.x | Yes |
| < 4.0 | No |

## Reporting a vulnerability

**Do not open a public issue for a vulnerability.**

Report it privately through GitHub: on this repository, open the **Security** tab and choose
**Report a vulnerability**. Please include:

- the Full Speckit version (`VERSION`) and how you installed it (online, offline zip, platform);
- the affected file, script or agent definition;
- steps to reproduce, and what an attacker could achieve;
- any suggested fix.

You should get a first answer within 7 days. We will agree on a disclosure date with you once a fix
is available, and credit you in the release notes unless you prefer otherwise.

## In scope

- Installers and upgrade scripts (`bootstrap.*`, `install.*`, `upgrade-bundle.ps1`,
  `build-offline-bundle.*`): path traversal, writing outside the target project, unsafe overwrites,
  command injection through options or project paths.
- Integrity of the offline bundle and of what gets installed:
  - `SHA256SUMS.txt` in each payload covers uv, the CPython tree and the wheels; `bootstrap.*`
    checks every file, and refuses unlisted files and links that leave their folder, before
    running anything from the payload. Older zips, whose sums did not cover `python/`, are
    refused.
  - Wheels are downloaded with `--require-hashes` from `requirements/offline-*.txt`; online
    installs use the same files as constraints.
  - Each extension in `extensions.lock.json` is pinned to a `commit`, and vendored or mirrored
    copies to a `contentSha256` tree hash, checked before they are copied into a project.
  - The release zips are not signed yet: their `.sha256` files only detect corruption when they are
    fetched from the same place as the zip.
- Credential handling: the Jira token in `~/.full-speckit/secrets/`, MCP registration, and anything
  that could leak a secret into git, logs, agent instructions or evidence bundles
  (`tools/ops.py` redaction, `tools/trace.py` exports).
- The harness and hooks (`harness/`): bypasses of write scopes, tool or MCP blocking, and
  permission rules that the documentation says are enforced.

## Out of scope

- Vulnerabilities in third-party components (Spec Kit, uv, CPython, Python wheels, the extensions
  listed in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)). Report them upstream; tell us too if
  Full Speckit should change a pin.
- The behaviour of the coding agents themselves (Claude Code, GitHub Copilot, Codex).
- Issues that need an attacker who can already modify the starter or the target repository.

## Using Full Speckit safely

- Never commit tokens, passwords, `.env` files or secrets folders; keep credentials out of
  `CLAUDE.md`, `AGENTS.md`, Copilot instructions and Agent Skills.
- Verify an offline zip against its `.sha256` file before installing it, and get both from a
  source you trust (the GitHub release, or your internal artifact store).
- Installers write `.specify/full-speckit/install.log` (git-ignored). It never contains the Jira
  token, but it does contain local paths; check it before attaching it to a public issue.
- `uninstall.sh` / `uninstall.ps1` remove the machine setup and, with `--project` /
  `-ProjectPath`, the Full Speckit files from a project.
- Review each customer's AI, MCP, extension-license and data-residency policies before rollout
  ([docs/CUSTOMER-ADOPTION.en.md](docs/CUSTOMER-ADOPTION.en.md)).
