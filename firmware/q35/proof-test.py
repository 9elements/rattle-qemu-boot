#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Reject stale proof inputs and mutations without changing the shipped library."""

from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

root = Path(__file__).resolve().parents[2] / "rattle"
package = Path("firmware/q35/ranges")
controls = [
    ("lib.rt", "let mut count = 7;", "let mut count = 6;", "memory_map-loop-pos-init-goal"),
    ("lib.rt", "length <= 0x200", "length < 0x200", "setup-returns-clause-payload-goal"),
    ("lib.rt", "page.fill(0);", "page.fill(1);", "clear_page-returns-goal"),
    ("lib.rt", "chain.fill(0);", "chain.fill(1);", "clear_chain-returns-goal"),
    ("lib.rt", "computed == expected", "computed != expected", "equal_digest-returns-goal"),
    ("lib.rt", "&& at < start + len", "&& at <= start + len", "checksum_slot-returns-goal"),
    ("lib.rt", "width == 4 || width == 8", "width == 4 || width == 9", "relocation-returns-goal"),
    ("lib.rt", "(rom / 65536 - 1) as u8", "(rom / 65536) as u8", "smbios_size-returns-goal"),
    ("lib.rt", "length <= capacity - start", "length <= capacity", "within-returns-goal"),
]


def build(target, log, check=False, rejection=None):
    cmd = ["bazel", "build", "--noshow_progress", "--show_result=0", target]
    if check:
        cmd.append("--check_up_to_date")
    with log.open("w") as stream:
        result = subprocess.run(cmd, stdout=stream, stderr=subprocess.STDOUT, cwd=root)
    if rejection is None:
        result.check_returncode()
    elif not result.returncode or rejection not in log.read_text():
        sys.exit(f"expected rejection {rejection!r}, see {log}")
    print(log.stem, "rejected" if rejection is not None else "passed", flush=True)


def test(out):
    out.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="mutation-", dir=root / package.parent) as tmp:
        path = Path(tmp)
        shutil.copytree(root / package, path, dirs_exist_ok=True)
        label = path.relative_to(root)
        target = f"//{label}:q35_ranges"
        build(target, out / "positive.log")
        build(target, out / "current.log", True)
        stem = root / "bazel-bin" / label / "q35_ranges"
        for ext in (() if "--mutations" in sys.argv else ("theorem", "typing", "rti", "rto")):
            artifact = stem.with_suffix("." + ext)
            artifact.unlink()
            build(target, out / f"missing-{ext}.log", True, "not up-to-date")
            build(target, out / f"restore-{ext}.log")
            artifact.unlink()
            artifact.write_bytes(b"stale")
            build(target, out / f"stale-{ext}.log", True, "not up-to-date")
            build(target, out / f"rebuild-{ext}.log")
        for module, before, after, goal in controls:
            if len(sys.argv) > 3 and not goal.startswith(tuple(sys.argv[3:])):
                continue
            source = path / "src" / module
            original = source.read_text()
            if original.count(before) != 1:
                sys.exit(f"missing or ambiguous mutation for {goal}")
            source.write_text(original.replace(before, after))
            build(target, out / f"stale-{goal}.log", True, "not up-to-date")
            build(target, out / f"{goal}.log", rejection=goal)
            source.write_text(original)


if __name__ == "__main__":
    test(Path(sys.argv[1]).resolve())
