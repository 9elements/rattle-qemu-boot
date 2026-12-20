#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Regenerate the line inventory after proving and testing the indicated tree."""

from pathlib import Path
import subprocess
import sys

here = Path(__file__).resolve().parent
repo = here.parents[1]
inner = repo / "rattle/firmware/q35"
table = here / "COVERAGE.md"
rows = []


def count(lines):
    return sum(bool(line.strip()) and not line.lstrip().startswith(
        ("//", "/*", "# ", "#!", "-- ")) for line in lines)


def row(name, files, status, assumptions):
    size = sum(count((here / file).read_text().splitlines()) for file in files)
    rows.append((name, [size if status == n else 0 for n in range(3)], assumptions))


def generate():
    row("Range predicate", [inner / "ranges/src/lib.rt"], 0, "x86-64 MIR, core contracts")
    row("Linux parameters and copies", ["linux/main.rt"], 2, "physical slices, nonaliasing, header and E820 checks")
    row("Platform and tables", ["distro/main.rt"], 2, "DMA snapshots, memory map, ACPI graph, SMBIOS, PCI")
    row("Kernel digest", ["distro/sha256.rt"], 1, "SHA-256 implementation and trusted pin")
    row("Reset and paging", ["reset.S", "rom.ld"], 2, "reset state, ROM, scratch RAM, CPU features")
    row("Input and handoff", ["linux/fw_cfg.S"], 2, "fw_cfg, DMA, CPU state and Linux ABI")
    row("Chipset, PCI and SMP", ["distro/platform.S"], 2, "Q35 devices, APIC, AP startup and parking")
    row("VirtIO disk", ["distro/block.S"], 2, "device ownership, descriptors, completion, reset")
    row("Host image", ["pack.py", "distro/pin.py"], 2, "ELF layout, extent and kernel provenance")
    row("Build and evidence", ["linux/build.sh", "checked.py", inner / "checked.bzl", inner / "BUILD.bazel"],
        2, "Bazel graph, snapshots, cache and tool integrity")
    changes = subprocess.check_output(["git", "diff", "-U0", "3237c1496bb7566637d2bacf51c67d8c984d4e56",
                                       "--", "rattle/compiler"], text=True, cwd=repo)
    additions = [s[1:] for s in changes.splitlines() if s.startswith("+") and not s.startswith("+++")]
    rows.append(("Q35 compiler delta", [0, 0, count(additions)], "CLI, starter, fixups, stack, backend"))
    total = [sum(numbers[n] for _, numbers, _ in rows) for n in range(3)]
    result = ["| Component | Proved | Tested only | Trusted | Remaining assumptions |",
              "|---|---:|---:|---:|---|"]
    for name, numbers, note in rows + [("Total", total, "See boundaries below")]:
        result.append(f"| {name} | {numbers[0]} | {numbers[1]} | {numbers[2]} | {note} |")
    return "\n".join(result)


before, _, after = table.read_text().split("<!-- counts -->")
updated = before + "<!-- counts -->\n" + generate() + "\n<!-- counts -->" + after
if sys.argv[1:] == ["--write"]:
    table.write_text(updated)
elif updated != table.read_text():
    sys.exit("Stale Q35 coverage table")
