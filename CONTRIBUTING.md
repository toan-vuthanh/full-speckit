# Contributing to Full Speckit

Thanks for helping. Issues and pull requests are welcome in English or Vietnamese.

## Before you start

- **Bugs:** open an issue with the Full Speckit version (`VERSION`), OS, agent (`claude`, `copilot`,
  `codex`), profile, the exact command and its output. Run it again with `--dry-run` / `-DryRun` if
  that helps show the problem.
- **Security problems:** do not open an issue; follow [SECURITY.md](SECURITY.md).
- **Bugs in a bundled extension** (see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)): report them
  to the upstream repository. Open an issue here only if Full Speckit should change a pin, a patch
  or how it installs the extension.
- **Larger changes** (new profile, new extension, workflow or harness changes): open an issue first
  so we can agree on the approach.

## Development setup

You need Git, Python 3.12+ and Bash. PowerShell 7 (`pwsh`) is needed for the `.ps1` scripts and
`checks/validate-bundle.ps1`; the Spec Kit CLI 1.4.5+ is needed for install tests and the demo.

```bash
git clone <this repository>
cd full-speckit
python3 -m unittest discover -s tests
```

## Checks to run before a pull request

The same checks run in CI (`.github/workflows/ci.yml`):

```bash
python3 -m unittest discover -s tests
(cd examples/room-booking && PYTHONPATH=src:tests python3 -m unittest discover -s tests)
for f in $(git ls-files '*.sh'); do bash -n "$f"; done
shellcheck -S error $(git ls-files '*.sh')
```

When you change installers, profiles, bundles, workflows or presets, also run:

```bash
pwsh -File checks/validate-bundle.ps1
bash install.sh --target /tmp/fs-sandbox --profile full-governed --integration claude --force
bash checks/validate-install.sh /tmp/fs-sandbox full-governed claude
```

`bash examples/run-demo.sh` exercises the whole flow end to end in about a minute.

## Rules that keep the starter consistent

- **Keep Windows and macOS/Linux in step.** A behaviour change in `install.ps1` / `bootstrap.ps1`
  usually needs the same change in `install.sh` / `bootstrap.sh`. Bundle installation logic lives in
  three places: `Install-ProfileBundle` in `install.ps1`, `lib/profile_bundle.py` and
  `checks/validate-install.ps1`.
- **Line endings** are set in `.gitattributes`: `*.sh` and `*.py` use LF, `*.ps1` uses CRLF. Do not
  copy scripts between machines outside Git; a `.sh` file with CRLF fails on macOS and Linux.
- **Version pins.** If you edit `workflows/full-speckit-delivery/` or
  `presets/full-speckit-governance/`, bump its version and the matching pin in all five
  `bundles/*/bundle.yml`.
- **Third-party code.** Do not edit `vendor/mirror/`: it holds unmodified upstream snapshots. Patched
  extensions live in `vendor/extensions/` and each patch is listed in `vendor/README.md`. Any new or
  updated extension must have a license that allows redistribution, recorded in
  `THIRD_PARTY_NOTICES.md`; extensions without one are installed online only.
- **Never commit** secrets, `.env` files, customer data, `vendor/offline*/` or `dist/`.
- **Docs.** Update `README.md` and `README.vi.md` together. Detailed guides in `docs/` exist in
  Vietnamese (`NAME.md`) and English (`NAME.en.md`); update both when you change one.

Upgrading pins and building offline zips are maintainer tasks; see
[docs/MAINTAINER.en.md](docs/MAINTAINER.en.md).

## Pull requests

- Keep each pull request focused on one change, and explain why it is needed.
- Add or update tests in `tests/` for changes to `tools/`, `harness/` or `lib/`.
- Note any user-visible change so it can go into the release notes. Versioning follows SemVer as
  described in `docs/MAINTAINER.md`.

By contributing, you agree that your contribution is licensed under the [MIT License](LICENSE).
