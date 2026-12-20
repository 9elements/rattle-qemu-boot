#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Reject stale proof inputs and mutations without changing the shipped library."""

from pathlib import Path
import shutil
import subprocess
import argparse
import sys
import tempfile

root = Path(__file__).resolve().parents[2] / "rattle"
controls = {"ranges": [
    ("lib.rt", "total = 0_u8", "total = 1_u8", "residue-loop-value-init-goal"),
    ("lib.rt", "length, needed as u32)", "length, 0)", "setup-returns-clause-extent-goal"),
    ("lib.rt", "checksum(anchor, 5, 0, 24)", "checksum(anchor, 5, 0, 23)", "smbios-returns-clause-anchor_sum-goal"),
    ("lib.rt", "map <= 2560", "map <= 2561", "boot_sizes-returns-goal"),
    ("lib.rt", "size == reported", "size != reported", "kernel_size-returns-goal"),
    ("lib.rt", "cpus <= 8 && root", "cpus <= 9 && root", "platform_sizes-returns-goal"),
    ("lib.rt", "let mut count = 7;", "let mut count = 6;", "memory_map-loop-pos-init-goal"),
    ("lib.rt", "length <= 0x200", "length < 0x200", "setup-returns-clause-payload-goal"),
    ("lib.rt", "page.fill(0);", "page.fill(1);", "clear_page-returns-goal"),
    ("lib.rt", "chain.fill(0);", "chain.fill(1);", "clear_chain-returns-goal"),
    ("lib.rt", "&& at < start + len", "&& at <= start + len", "checksum_slot-returns-goal"),
    ("lib.rt", "width == 4 || width == 8", "width == 4 || width == 9", "relocation-returns-goal"),
    ("lib.rt", "(rom / 65536 - 1) as u8", "(rom / 65536) as u8", "smbios_size-returns-goal"),
    ("lib.rt", "length <= capacity - start", "length <= capacity", "within-returns-goal"),
], "sha": [
    ("lib.rt", "computed == expected", "computed != expected", "equal_digest-returns-goal"),
    ("lib.rt", "n - pos < 56", "n - pos < 57", "digest-returns-goal"),
    ("lib.rt", "buf[i] = 128", "buf[i] = 1", "tail-returns-goal"),
    ("lib.rt", "add(v[7])", "add(v[6])", "compress-returns-goal"),
    ("lib.rt", "if expected.len() != 32", "if expected.len() != 31", "matches-returns-then-len-gt67108864-clause-exact-goal"),
], "io": [
    ("lib.rt", "size as usize + 511", "size as usize + 510", "transfer-returns-clause-rounded-goal"),
    ("lib.rt", "ring[6] = size as u32", "ring[6] = 0", "descriptor-returns-clause-chain-goal"),
    ("lib.rt", "used as usize == requested + 1", "used as usize == requested", "completed-returns-goal"),
    ("lib.rt", "(base + size) as u32", "(base + size - 1) as u32", "allocate-returns-clause-range-goal"),
    ("lib.rt", "ring[3] = 0x10001", "ring[3] = 1", "descriptor-returns-clause-chain-goal"),
    ("lib.rt", "ring[7] == 0x20003", "ring[7] == 3", "intact-returns-goal"),
    ("lib.rt", "|| !intact(ring", "|| intact(ring", "request-returns-then-offset-total-clause-prior-goal"),
], "policy": [
    ("lib.rt", "map, kernel, initrd, eight(info, 16)", "map, kernel, initrd, eight(info, 8)", "sizes-returns-clause-fields-goal"),
    ("lib.rt", "length, pages)", "length, 0)", "parameters-returns-clause-window-goal"),
    ("lib.rt", "if !q35_memory::validate", "if q35_memory::validate", "parameters-returns-clause-map-goal"),
    ("lib.rt", "let size = four(pin, 8)", "let size = four(pin, 4)", "pinned-returns-goal"),
    ("lib.rt", "info[24], info[25]", "info[25], info[24]", "lengths-returns-clause-fields-goal"),
    ("lib.rt", "&& q35_memory::graph", "&& !q35_memory::graph", "platform-returns-clause-topology-goal"),
    ("lib.rt", "four(mail, 16) == end", "four(mail, 16) != end", "resource-returns-goal"),
    ("lib.rt", "four(mail, 20), mail[24]", "four(mail, 20), mail[25]", "disk-returns-clause-completion-goal"),
    ("lib.rt", "four(mail, 20), mail[24]", "four(mail, 4), mail[24]", "disk-returns-clause-completion-goal"),
], "memory": [
    ("lib.rt", "xs[i + 6], xs[i + 7]", "xs[i + 7], xs[i + 6]", "eight-returns-goal"),
    ("lib.rt", "end == 0x7fe00000", "end == 0x80000000", "allowed-returns-goal"),
    ("lib.rt", "0x7fe00000, 0x100000, 4", "0x7fe00000, 0x100000, 2", "fixed-returns-clause-reserved-goal"),
    ("lib.rt", "start < previous", "start < previous && i == 0", "validate-loop-i-preserved-goal"),
    ("lib.rt", "BASE + h + 116)", "BASE + h + 115)", "roots-returns-goal"),
    ("lib.rt", "eight(f, 140) == 0x7fe00040", "eight(f, 140) == 0x7fe00041", "firmware-returns-goal"),
    ("lib.rt", "eight(t, h + 100) == ecam", "eight(t, h + 100) != ecam", "devices-returns-goal"),
    ("lib.rt", "xs[off + 3] as usize != i", "xs[off + 3] as usize > i", "processors-loop-i-preserved-goal"),
    ("lib.rt", "started != (1_u32 << count) - 1", "started != (1_u32 << count)", "processors-returns-clause-mask-goal"),
    ("lib.rt", "eight(page, 0x70) != 0xf0000", "eight(page, 0x70) != 0xf0010", "validate-returns-clause-rsdp-goal"),
], "launch": [
    ("lib.rt", "0xfff3 + displacement", "0xfff2 + displacement", "reset-returns-goal"),
    ("lib.rt", "0x61000 + 4096", "0x61000 + 2048", "ap_stack-returns-clause-valid-goal"),
    ("lib.rt", "else { (true, false) }", "else { (true, true) }", "stage_leaf-returns-clause-executable-goal"),
    ("lib.rt", "0x8000000000000083", "0x83", "expected-returns-clause-ram-goal"),
    ("lib.rt", "dst % 4096 == 0", "dst % 2048 == 0", "segment-returns-goal"),
    ("lib.rt", "entry as usize) <", "entry as usize) <=", "layout-returns-clause-entry_point-goal"),
    ("lib.rt", "size as usize + 0x1fffff", "size as usize + 0x1ffffe", "handoff-returns-clause-window-goal"),
]}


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


def test(out, name, mutations):
    package = Path("firmware/q35") / name
    crate = "q35_" + name
    out.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="mutation-", dir=root / package.parent) as tmp:
        path = Path(tmp)
        shutil.copytree(root / package, path, dirs_exist_ok=True)
        label = path.relative_to(root)
        target = f"//{label}:{crate}"
        build(target, out / "positive.log")
        build(target, out / "current.log", True)
        stem = root / "bazel-bin" / label / crate
        for ext in (() if mutations else ("theorem", "typing", "rti", "rto")):
            artifact = stem.with_suffix("." + ext)
            artifact.unlink()
            build(target, out / f"missing-{ext}.log", True, "not up-to-date")
            build(target, out / f"restore-{ext}.log")
            artifact.unlink()
            artifact.write_bytes(b"stale")
            build(target, out / f"stale-{ext}.log", True, "not up-to-date")
            build(target, out / f"rebuild-{ext}.log")
        for index, (module, before, after, goal) in enumerate(controls[name], 1):
            case = f"{index:02}-{goal}"
            source = path / "src" / module
            original = source.read_text()
            if original.count(before) != 1:
                sys.exit(f"missing or ambiguous mutation for {goal}")
            source.write_text(original.replace(before, after))
            build(target, out / f"stale-{case}.log", True, "not up-to-date")
            build(target, out / f"{case}.log", rejection=goal)
            source.write_text(original)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("out", type=Path)
    parser.add_argument("--mutations", action="store_true", help="skip artifact deletion tests")
    parser.add_argument("--library", choices=controls)
    args = parser.parse_args()
    for name in ([args.library] if args.library else controls):
        test(args.out.resolve() / name, name, args.mutations)
