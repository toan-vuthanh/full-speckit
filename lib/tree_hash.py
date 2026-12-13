#!/usr/bin/env python3
"""Content hash of an extension folder, recorded as contentSha256 in extensions.lock.json.

    python3 lib/tree_hash.py DIR            prints the hash of DIR
    python3 lib/tree_hash.py DIR EXPECTED   exits 1 (with a message) when DIR does not match

The hash must not depend on the platform or on how the folder was checked out, so:
  - .git and __pycache__ folders and .DS_Store files are skipped;
  - CRLF is read as LF (Git on Windows may convert line endings);
  - paths use '/' and are sorted by code point.
Each file contributes "<sha256 of its normalised bytes>  <relative path>\\n"; the result is the
SHA-256 of those lines. Get-TreeSha256 in lib/manifest.ps1 implements the same rule.
"""
import hashlib
import os
import sys

SKIPPED_DIRS = {".git", "__pycache__"}
SKIPPED_FILES = {".DS_Store"}


def tree_sha256(root):
    entries = []
    for current, dirs, files in os.walk(root):
        dirs[:] = [name for name in dirs if name not in SKIPPED_DIRS]
        for name in files:
            if name in SKIPPED_FILES:
                continue
            path = os.path.join(current, name)
            relative = os.path.relpath(path, root).replace(os.sep, "/")
            with open(path, "rb") as handle:
                data = handle.read().replace(b"\r\n", b"\n")
            entries.append((relative, hashlib.sha256(data).hexdigest()))
    entries.sort(key=lambda item: item[0])
    manifest = "".join(f"{digest}  {relative}\n" for relative, digest in entries)
    return hashlib.sha256(manifest.encode("utf-8")).hexdigest()


def main(argv):
    if len(argv) not in (2, 3) or not os.path.isdir(argv[1]):
        print(__doc__.strip().splitlines()[2], file=sys.stderr)
        return 2
    actual = tree_sha256(argv[1])
    if len(argv) == 2:
        print(actual)
        return 0
    if actual != argv[2].strip().lower():
        print(f"content of {argv[1]} does not match extensions.lock.json (expected {argv[2]}, got {actual})", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
