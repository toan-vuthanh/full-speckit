#!/usr/bin/env python3
"""CycloneDX 1.5 SBOM for a Full Speckit release zip (stdlib only).

    python tools/release_sbom.py --payload vendor/offline [--payload vendor/offline-macos] > sbom.cdx.json

Lists what the zip ships: the Python wheels and CPython builds found in each payload (with the
SHA-256 from its SHA256SUMS.txt), uv, and the extensions pinned in extensions.lock.json
(vendored or mirrored copies with their commit, online-only ones as external references).
"""
import argparse
import datetime
import json
import pathlib
import re
import sys
import uuid

ROOT = pathlib.Path(__file__).resolve().parents[1]
WHEEL = re.compile(r"^(?P<name>[^-]+)-(?P<version>[^-]+)(-\d[^-]*)?-[^-]+-[^-]+-[^-]+\.whl$")


def read_sums(payload):
    sums = {}
    path = payload / "SHA256SUMS.txt"
    if path.is_file():
        for line in path.read_text(encoding="utf-8").splitlines():
            digest, _, relative = line.partition("  ")
            if relative:
                sums[relative.strip()] = digest.strip()
    return sums


def payload_components(payload, components):
    sums = read_sums(payload)
    for wheel in sorted((payload / "wheels").glob("*.whl")):
        match = WHEEL.match(wheel.name)
        if not match:
            continue
        name = match.group("name").replace("_", "-").lower()
        version = match.group("version")
        component = {"type": "library", "name": name, "version": version,
                     "purl": f"pkg:pypi/{name}@{version}?file_name={wheel.name}",
                     "bom-ref": f"pkg:pypi/{name}@{version}?file_name={wheel.name}"}
        digest = sums.get(f"wheels/{wheel.name}")
        if digest:
            component["hashes"] = [{"alg": "SHA-256", "content": digest}]
        components[component["bom-ref"]] = component
    python_root = payload / "python"
    for build in sorted(python_root.iterdir()) if python_root.is_dir() else []:
        match = re.match(r"^cpython-(\d+\.\d+\.\d+)", build.name)
        if build.is_dir() and match:
            reference = f"pkg:generic/cpython@{match.group(1)}?build={build.name}"
            components[reference] = {"type": "application", "name": "cpython", "version": match.group(1),
                                     "description": f"python-build-standalone {build.name}", "bom-ref": reference,
                                     "licenses": [{"license": {"id": "PSF-2.0"}}]}


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--payload", action="append", default=[], help="payload folder (repeatable)")
    args = parser.parse_args()

    version = (ROOT / "VERSION").read_text(encoding="utf-8").strip()
    prerequisites = json.loads((ROOT / "prerequisites.lock.json").read_text(encoding="utf-8"))
    lock = json.loads((ROOT / "extensions.lock.json").read_text(encoding="utf-8"))
    components = {}
    for folder in args.payload:
        payload = (ROOT / folder) if not pathlib.Path(folder).is_absolute() else pathlib.Path(folder)
        if not payload.is_dir():
            sys.exit(f"payload folder not found: {folder}")
        payload_components(payload, components)
    uv_versions = {block.get("uvVersion") for block in (prerequisites.get("offline", {}), prerequisites.get("offlineMacos", {})) if block.get("uvVersion")}
    for uv_version in sorted(uv_versions):
        reference = f"pkg:github/astral-sh/uv@{uv_version}"
        components[reference] = {"type": "application", "name": "uv", "version": uv_version, "bom-ref": reference,
                                 "purl": reference, "licenses": [{"expression": "MIT OR Apache-2.0"}]}
    for entry in lock.get("extensions", []):
        if entry.get("bundled"):
            continue
        repository = entry.get("repository", "")
        match = re.match(r"https://github\.com/([^/]+)/([^/]+?)(?:\.git)?/?$", repository)
        purl = f"pkg:github/{match.group(1)}/{match.group(2)}@{entry.get('commit') or entry.get('ref')}" if match else None
        reference = purl or f"extension:{entry['id']}@{entry.get('version')}"
        component = {"type": "library", "name": f"spec-kit-extension-{entry['id']}", "version": entry.get("version"),
                     "bom-ref": reference,
                     "externalReferences": [{"type": "vcs", "url": repository}] if repository else []}
        if purl:
            component["purl"] = purl
        if entry.get("contentSha256"):
            component["properties"] = [{"name": "full-speckit:contentSha256", "value": entry["contentSha256"]}]
        if entry.get("onlineOnly"):
            component["scope"] = "excluded"
            component["description"] = "Not redistributed; installed from its Git commit by online installs."
        components[reference] = component

    sbom = {
        "bomFormat": "CycloneDX", "specVersion": "1.5", "version": 1,
        "serialNumber": f"urn:uuid:{uuid.uuid4()}",
        "metadata": {
            "timestamp": datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds"),
            "component": {"type": "application", "name": "full-speckit", "version": version, "bom-ref": "full-speckit"},
            "tools": {"components": [{"type": "application", "name": "full-speckit release_sbom.py"}]},
        },
        "components": [components[key] for key in sorted(components)],
    }
    json.dump(sbom, sys.stdout, indent=2, ensure_ascii=False)
    sys.stdout.write("\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
