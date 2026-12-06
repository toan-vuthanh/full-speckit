# Third-party notices

Full Speckit is MIT-licensed (see [LICENSE](LICENSE)). It redistributes or installs the third-party
components below. Each keeps its own license; license texts ship next to each component
(`LICENSE` in each extension folder, `*.dist-info/` inside each wheel, `LICENSE.txt` in the bundled
CPython, `third_party/uv/` for uv).

Full Speckit is an independent project and is not affiliated with or endorsed by GitHub, Anthropic,
OpenAI, Astral or the Python Software Foundation. Product names are used only to identify the
software they refer to.

## In this repository

### Spec Kit extensions (`vendor/`)

| Extension | Version | Upstream | License | Copy |
|---|---|---|---|---|
| doctor | 1.0.0 | https://github.com/KhawarHabibKhan/spec-kit-doctor | none published | **not redistributed**: installed from Git |
| discovery | 0.2.0 | https://github.com/bigsmartben/spec-kit-discovery | MIT | unmodified mirror |
| arch | 1.2.2 | https://github.com/bigsmartben/spec-kit-arch | MIT | unmodified mirror |
| brownfield | 1.0.0 | https://github.com/Quratulain-bilal/spec-kit-brownfield | MIT | unmodified mirror |
| bugfix | 1.1.0 | https://github.com/Quratulain-bilal/spec-kit-bugfix | MIT | unmodified mirror |
| ripple | 1.1.0 | https://github.com/chordpli/spec-kit-ripple | MIT | unmodified mirror |
| github-issues | 1.0.0 | https://github.com/Fatima367/spec-kit-github-issues | MIT | unmodified mirror |
| tinyspec | 1.0.0 | https://github.com/Quratulain-bilal/spec-kit-tinyspec | MIT | unmodified mirror |
| verify | 1.0.3 | https://github.com/ismaelJimenez/spec-kit-verify | MIT | patched (see vendor/README.md) |
| qa | 1.0.0 | https://github.com/arunt14/spec-kit-qa | MIT | unmodified mirror |
| security-review | 1.6.1 | https://github.com/DyanGalih/spec-kit-security-review | MIT | unmodified mirror |
| pr-bridge | 1.0.0 | https://github.com/Quratulain-bilal/spec-kit-pr-bridge- | MIT | patched (see vendor/README.md) |
| ci-guard | 1.0.0 | https://github.com/Quratulain-bilal/spec-kit-ci-guard | MIT | patched (see vendor/README.md) |
| jira | 3.0.0 | https://github.com/mbachorik/spec-kit-jira | MIT | unmodified mirror |
| token-analyzer | 0.1.0 | https://github.com/coderandhiker/spec-kit-token-analyzer | MIT | patched (see vendor/README.md) |
| roadmap | 0.1.1 | https://github.com/srobroek/speckit-roadmap | Apache-2.0 | unmodified mirror |
| scope | 1.0.0 | https://github.com/Quratulain-bilal/spec-kit-scope- | MIT | unmodified mirror |
| orchestrator | 1.0.0 | https://github.com/Quratulain-bilal/spec-kit-orchestrator | none published | **not redistributed**: installed from Git |
| refine | 1.0.0 | https://github.com/Quratulain-bilal/spec-kit-refine | MIT | unmodified mirror |

> `doctor` and `orchestrator` declare MIT in `extension.yml`, but neither upstream repository
> (pinned tag or default branch) contained a license text as of 2026-12-06. They are therefore not
> included in this repository or the offline zips; installers clone them from upstream at install
> time, and offline installs skip them.

## In the offline release zips only

These are not committed to git; `build-offline-bundle.*` downloads them into `vendor/offline*/`.

| Component | Version | License | Notes |
|---|---|---|---|
| [CPython](https://www.python.org/) via [python-build-standalone](https://github.com/astral-sh/python-build-standalone) | 3.12.13 | PSF-2.0 (+ bundled libraries: OpenSSL Apache-2.0, SQLite public domain, Tcl/Tk, libffi, zlib, xz, bzip2, mpdecimal, expat; see `LICENSE.txt` in the interpreter) | Windows x86_64, macOS arm64/x86_64 |
| [uv / uvx](https://github.com/astral-sh/uv) | 0.11.3 | MIT OR Apache-2.0 | texts in `third_party/uv/` |
| [Spec Kit CLI](https://github.com/github/spec-kit) (`specify_cli` wheel) | 1.4.5 | MIT | also provides the bundled `bug`, `assess`, `github` extensions |

### Python wheels

| Package | Version | License | Platforms |
|---|---|---|---|
| [annotated_doc](https://github.com/fastapi/annotated-doc) | 0.0.7 | MIT | Windows, macOS |
| [annotated_types](https://github.com/annotated-types/annotated-types) | 0.8.0 | MIT | Windows, macOS |
| [anyio](https://github.com/agronholm/anyio) | 4.16.0 | MIT | Windows, macOS |
| attrs | 26.1.0 | MIT | Windows, macOS |
| [cffi](https://github.com/python-cffi/cffi) | 2.1.1 | MIT-0 | Windows, macOS |
| [click](https://github.com/pallets/click/) | 8.5.1 | BSD-3-Clause | Windows, macOS |
| [colorama](https://github.com/tartley/colorama) | 0.4.6 | BSD License | Windows |
| [cryptography](https://github.com/pyca/cryptography) | 48.0.1 | Apache-2.0 OR BSD-3-Clause | macOS |
| [cryptography](https://github.com/pyca/cryptography) | 51.0.0 | Apache-2.0 OR BSD-3-Clause | Windows, macOS |
| [h11](https://github.com/python-hyper/h11) | 0.16.0 | MIT License | Windows, macOS |
| [httpcore2](https://github.com/pydantic/httpx2) | 2.17.0 | BSD-3-Clause | Windows, macOS |
| [httpx2](https://github.com/pydantic/httpx2) | 2.17.0 | BSD-3-Clause | Windows, macOS |
| [idna](https://github.com/kjd/idna) | 3.20 | BSD-3-Clause | Windows, macOS |
| [json5](https://github.com/dpranke/pyjson5) | 0.17.3 | Apache-2.0 | Windows, macOS |
| [jsonschema](https://github.com/python-jsonschema/jsonschema) | 4.26.0 | MIT | Windows, macOS |
| [jsonschema_specifications](https://github.com/python-jsonschema/jsonschema-specifications) | 2025.9.1 | MIT | Windows, macOS |
| [lark](https://github.com/lark-parser/lark) | 1.3.1 | MIT License | Windows, macOS |
| [markdown_it_py](https://github.com/executablebooks/markdown-it-py) | 4.3.0 | MIT License | Windows, macOS |
| [mcp](https://modelcontextprotocol.io) | 2.3.0 | MIT License | Windows, macOS |
| [mcp_types](https://modelcontextprotocol.io) | 2.3.0 | MIT License | Windows, macOS |
| [mdurl](https://github.com/executablebooks/mdurl) | 0.1.2 | MIT License | Windows, macOS |
| [opentelemetry_api](https://github.com/open-telemetry/opentelemetry-python/tree/main/opentelemetry-api) | 1.45.3 | Apache-2.0 | Windows, macOS |
| [packaging](https://github.com/pypa/packaging) | 26.4 | Apache-2.0 OR BSD-2-Clause | Windows, macOS |
| [pathspec](https://github.com/cpburnz/python-pathspec) | 1.1.1 | Mozilla Public License 2.0 (MPL 2.0) | Windows, macOS |
| [pycparser](https://github.com/eliben/pycparser) | 3.12 | BSD-3-Clause | Windows, macOS |
| [pydantic](https://github.com/pydantic/pydantic) | 2.14.4 | MIT | Windows, macOS |
| [pydantic_core](https://github.com/pydantic) | 2.50.5 | MIT | Windows, macOS |
| [pygments](https://pygments.org) | 2.21.0 | BSD-2-Clause | Windows, macOS |
| [pyjwt](https://github.com/jpadilla/pyjwt) | 2.15.1 | MIT | Windows, macOS |
| [python_multipart](https://github.com/Kludex/python-multipart) | 0.0.34 | Apache-2.0 | Windows, macOS |
| [pywin32](https://github.com/mhammond/pywin32) | 312 | Python Software Foundation License | Windows |
| [pyyaml](https://github.com/yaml/pyyaml) | 6.0.4 | MIT License | Windows, macOS |
| [readchar](https://pypi.org/project/readchar) | 4.2.2 | MIT License | Windows, macOS |
| [referencing](https://github.com/python-jsonschema/referencing) | 0.37.0 | MIT | Windows, macOS |
| [rich](https://github.com/Textualize/rich) | 15.0.0 | MIT License | Windows, macOS |
| [rpds_py](https://github.com/crate-py/rpds) | 2026.9.1 | MIT | Windows, macOS |
| [shellingham](https://github.com/sarugaku/shellingham) | 1.5.4 | ISC License (ISCL) | Windows, macOS |
| [sse_starlette](https://github.com/sysid/sse-starlette) | 3.7.1 | BSD-3-Clause | Windows, macOS |
| [starlette](https://github.com/Kludex/starlette) | 1.10.0 | BSD-3-Clause | Windows, macOS |
| [truststore](https://github.com/sethmlarson/truststore) | 0.10.5 | MIT | Windows, macOS |
| [typer](https://github.com/fastapi/typer) | 0.29.3 | MIT | Windows, macOS |
| [typing_extensions](https://github.com/python/typing_extensions) | 4.16.0 | PSF-2.0 | Windows, macOS |
| [typing_inspection](https://github.com/pydantic/typing-inspection) | 0.4.5 | MIT | Windows, macOS |
| [uvicorn](https://uvicorn.dev/) | 0.55.0 | BSD-3-Clause | Windows, macOS |

`pathspec` is MPL-2.0 (file-level copyleft). It is redistributed unmodified; its source is at
https://github.com/cpburnz/python-pathspec.

Regenerate the wheel table after changing `prerequisites.lock.json` by reading each wheel's
`*.dist-info/METADATA` (`License-Expression`, or `License` / license classifiers).
