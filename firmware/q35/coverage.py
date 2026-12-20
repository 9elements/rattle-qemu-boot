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
by_kind = {}
baseline = {
    "Reset and handoff assembly": 307,
    "Unsafe physical access and dispatch": 152,
    "Device I/O and SMP assembly": 633,
    "Q35 runtime": 30,
    "CLI and code generation": 45,
    "Build scripts, packer and linker script": 384,
}


def count(lines):
    return sum(bool(line.strip()) and not line.lstrip().startswith(
        ("//", "/*", "# ", "#!", "-- ")) for line in lines)


def trusted(kind, name, size, assumptions):
    by_kind[kind] = by_kind.get(kind, 0) + size
    rows.append((name, [0, 0, size], assumptions))


def files(*paths):
    return sum(count((here / path).read_text().splitlines()) for path in paths)


def additions(directory):
    diff = subprocess.check_output(["git", "diff", "-U0", "3237c1496bb7566637d2bacf51c67d8c984d4e56",
                                    "--", "rattle/compiler/" + directory], text=True, cwd=repo)
    return count(s[1:] for s in diff.splitlines() if s.startswith("+") and not s.startswith("+++"))


def contracts(library, groups):
    starts = []
    for key, _, _ in groups:
        pos = library.index(key)
        starts.append(pos if key.startswith(("const ", "pub const ")) else library.rindex("#[total]", 0, pos))
    starts[0] = 0
    for (_, name, note), start, end in zip(groups, starts, starts[1:] + [len(library)]):
        rows.append((name, [count(library[start:end].splitlines()), 0, 0], note))


def generate():
    library = (inner / "ranges/src/lib.rt").read_text()
    groups = [
        ("pub fn within(", "Range predicate", "exact containment on x86-64"),
        ("pub fn checksum_slot(", "ACPI field bounds", "checksum position and relocation width"),
        ("pub fn smbios_size(", "SMBIOS size", "exact 64 KiB encoding"),
        ("fn residue(", "Checksum update", "sum modulo 256, one-byte frame, no writes on rejection"),
        ("pub fn smbios(", "SMBIOS anchor and type 0", "size and anchor sum proved, remaining records opaque"),
        ("pub fn word(", "Byte access", "caller bounds, endian and copy semantics"),
        ("fn patch(", "ACPI linking and publication", "RSDP sums, FADT and MADT repair, final edges checked separately, AML opaque"),
        ("fn region(", "E820", "successful entry count and page bounds, ownership open"),
        ("pub const CMDLINE:", "Boot parameters", "command length and initrd profile"),
        ("pub fn clear_page(", "Zero page", "4096 zero bytes and setup chain clearing"),
        ("pub fn setup(", "bzImage", "entry, payload and init_size bounds, protocol semantics open"),
        ("pub fn boot_sizes(", "Adapter inputs", "exact length gates, snapshot and pointer provenance trusted"),
    ]
    contracts(library, groups)
    contracts((inner / "sha/src/lib.rt").read_text(), [
        ("const K:", "SHA-256 rounds", "word schedule, constants and transitions against the functional model"),
        ("fn compress(", "SHA-256 blocks", "feed-forward and all complete blocks in order"),
        ("fn tail(", "SHA-256 padding and output", "suffix, bit length, final block count and byte order"),
        ("pub fn equal_digest(", "Digest check", "exact equivalence to the model, trusted FIPS transcription, pin and DMA"),
    ])
    contracts((inner / "launch/src/lib.rt").read_text(), [
        ("pub fn reset(", "Reset, A20 and APs", "jump arithmetic, port bits and stack intervals, CPU semantics trusted"),
        ("pub fn stage_leaf(", "Stage permissions", "classification by segment starts, correct manifest assumed"),
        ("fn segment(", "Load layout", "segment bounds, file lengths and entry, loader copy and zeroing trusted"),
        ("pub fn handoff(", "Linux execution window", "page count and ceiling, protocol and actual mappings trusted"),
        ("fn check_leaf(", "Stage W^X", "512 snapshot leaves, active CR3 and CPU enforcement trusted"),
        ("fn expected(", "Other mappings", "upper levels and W^X for RAM and ROM leaves, snapshot and page walk trusted"),
    ])
    io = (inner / "io/src/lib.rt").read_text()
    cut = io.index("#[total]\nfn allocate(")
    rows.append(("VirtIO plan", [count(io[:cut].splitlines()), 0, 0],
                 "size, capacity, descriptor fields, completion, cooperative DMA"))
    rows.append(("PCI resources", [count(io[cut:].splitlines()), 0, 0],
                 "allocation bounds and ordering, trusted BAR probes and writes"))
    contracts((inner / "memory/src/lib.rt").read_text(), [
        ("fn four(", "E820 byte decoding", "indices and little-endian values, core integer contracts"),
        ("fn allowed(", "E820 entry policy", "exact usable extents, valid types, no overflow, Q35 profile"),
        ("fn region(", "E820 reservations", "low memory, PC hole, NVS, SMBIOS, ECAM and chipset reservations"),
        ("pub fn validate(", "E820 final map", "all pairs disjoint and ordered, coverage of kernel and high RAM, physical lifetime trusted"),
        ("fn residue(", "ACPI headers and CPUs", "sums, signatures, lengths, all processor IDs and exact startup mask"),
        ("const BASE:", "ACPI pointers and devices", "five root slots, FACS, DSDT, HPET, MCFG and WAET, trusted readback"),
        ("fn interrupts(", "ACPI graph", "reachable intervals disjoint, fixed QEMU layout and physical addresses"),
    ])
    contracts((inner / "policy/src/lib.rt").read_text(), [
        ("pub fn sizes(", "Boot policy", "serialized lengths, payload, final map and execution window"),
        ("pub fn pinned(", "Platform policy", "pin length, table limits and graph on success, trusted observations"),
        ("pub fn resource(", "Service policy", "mailbox outputs and disk dispatch, actual transfers trusted"),
    ])
    assembly, physical, device, runtime, backend, build = baseline
    trusted(physical, "Linux parameters and copies", files("linux/main.rt"), "physical slices, nonaliasing, dispatch")
    trusted(physical, "Platform and tables", files("distro/main.rt"), "physical slices, DMA snapshots, PCI")
    trusted(assembly, "Reset and paging", files("reset.S"), "reset state, ROM, scratch RAM, CPU features")
    fw = (here / "linux/fw_cfg.S").read_text().splitlines()
    split = fw.index("enter_linux:")
    trusted(assembly, "Linux handoff", count(fw[split:]), "CPU state and Linux ABI")
    trusted(device, "Input", count(fw[:split]), "fw_cfg and DMA")
    trusted(device, "Chipset, PCI and SMP", files("distro/platform.S"), "Q35 devices, APIC, AP startup and parking")
    trusted(device, "VirtIO disk", files("distro/block.S"), "device ownership, descriptors, completion, reset")
    trusted(build, "Host image", files("pack.py", "distro/pin.py", "rom.ld"), "ELF layout, extent and kernel provenance")
    trusted(build, "Build and evidence", files("linux/build.sh", "checked.py", "launch.py", inner / "checked.bzl",
                                             inner / "BUILD.bazel"), "Bazel graph, snapshots, cache and tool integrity")
    rt = additions("backend/runtime")
    trusted(runtime, "Runtime delta", rt, "starter, fixups, stack")
    trusted(backend, "Other compiler delta", additions("") - rt, "CLI, backend and link selection")
    total = [sum(numbers[n] for _, numbers, _ in rows) for n in range(3)]
    result = ["| Component | Proved | Tested only | Trusted | Remaining assumptions |",
              "|---|---:|---:|---:|---|"]
    for name, numbers, note in rows + [("Total", total, "See boundaries below")]:
        result.append(f"| {name} | {numbers[0]} | {numbers[1]} | {numbers[2]} | {note} |")
    result.extend(["", "## Trusted lines by kind", "",
                   "| Kind | 5f65c592d | Current | Change |", "|---|---:|---:|---:|"])
    assert sum(baseline.values()) == 1551 and sum(by_kind.values()) == total[2]
    for kind, old in list(baseline.items()) + [("Total", 1551)]:
        now = total[2] if kind == "Total" else by_kind[kind]
        result.append(f"| {kind} | {old} | {now} | {now - old:+d} |")
    return "\n".join(result)


before, _, after = table.read_text().split("<!-- counts -->")
updated = before + "<!-- counts -->\n" + generate() + "\n<!-- counts -->" + after
if sys.argv[1:] == ["--write"]:
    table.write_text(updated)
elif updated != table.read_text():
    sys.exit("Stale Q35 coverage table")
