#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Snapshot the approved objects. Run from the inner Bazel workspace."""

from hashlib import file_digest
from pathlib import Path
import shutil
import subprocess
import sys

TARGET = "//firmware/q35:checked"
MANIFEST = Path("bazel-bin/firmware/q35/checked.sha256")
LIBRARIES = ("library/core/core", "firmware/q35/ranges/q35_ranges",
             "firmware/q35/io/q35_io", "firmware/q35/launch/q35_launch",
             "firmware/q35/sha/q35_sha",
             "firmware/q35/policy/q35_policy",
             "firmware/q35/memory/q35_memory")


def digest(path):
    with path.open("rb") as f:
        return file_digest(f, "sha256").hexdigest()


def verify(snapshot, compiler, manifest):
    hashes = {}
    for entry in manifest.splitlines():
        expected, file = entry.split("  ", 1)
        path = Path(file)
        if file.startswith("bazel-out/"):
            path = Path("bazel-bin") / file.split("/", 3)[3]
        if path in hashes or digest(path) != expected:
            raise ValueError(f"duplicate or stale evidence for {path}")
        hashes[path] = expected
    if digest(compiler) != hashes[Path("bazel-bin/rattle")]:
        raise ValueError("firmware compiler differs from proof compiler")
    for lib in LIBRARIES:
        stem = Path("bazel-bin") / lib
        for ext in (".typing", ".contracts", ".rti", ".rtc", ".rto"):
            path = stem.with_suffix(ext)
            if path not in hashes or not path.stat().st_size:
                raise ValueError(f"missing proof or code for {path}")
            if ext in (".rti", ".rtc", ".rto"):
                copy = snapshot / path.name
                shutil.copyfile(path, copy)
                if digest(copy) != hashes[path]:
                    raise ValueError(f"changed during copy: {path}")
        # A non-sliced library's .typing contains its checked theorem.
        if not stem.with_suffix(".theorem").stat().st_size:
            raise ValueError(f"empty theorem for {stem}")
        if lib.startswith("firmware/"):
            for path in Path(lib).parent.rglob("*"):
                if path.is_file() and path not in hashes:
                    raise ValueError(f"untracked proof input {path}")


def main():
    snapshot, compiler = map(Path, sys.argv[1:])
    subprocess.run(["bazel", "build", "--check_up_to_date", "--noshow_progress",
                    "--show_result=0", TARGET], check=True)
    manifest = MANIFEST.read_text()
    verify(snapshot, compiler, manifest)
    (snapshot / "checked.sha256").write_text(manifest)
    print(manifest, end="")


if __name__ == "__main__":
    try:
        main()
    except (OSError, KeyError, ValueError, subprocess.CalledProcessError) as error:
        sys.exit(f"Q35 proof gate failed: {error}")
