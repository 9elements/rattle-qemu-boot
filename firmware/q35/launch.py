#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Check packed Linux ROMs against the launch library and the Q35 stub layout."""

import json
from pathlib import Path
from struct import pack, unpack_from
import subprocess
import sys

from checked import digest
from pack import STUB, TOP, image


def symbols(path):
    result = {}
    for line in subprocess.check_output(["nm", "--defined-only", path], text=True).splitlines():
        addr, _, name = line.split()
        if TOP - STUB <= int(addr, 16) < TOP:
            result[name] = int(addr, 16)
    return result


def instructions(rom, sym, distro):
    def expect(address, data):
        start = address - (TOP - len(rom))
        if start < 0 or rom[start:start + len(data)] != data:
            raise ValueError(f"unexpected launch bytes at {address:#x}")

    expect(0xffffe040, bytes.fromhex("fa fc e4 92 24 fe 0c 02 e6 92 2e 66 0f 01 16 88 e0 "
                                     "0f 20 c0 66 83 c8 01 0f 22 c0 66 ea 8e e0 ff ff 08 00"))
    expect(0xffffe068, pack("<4QHI", 0, 0x00cf9b000000ffff, 0x00cf93000000ffff,
                            0x00af9b000000ffff, 31, 0xffffe068))
    expect(0xffffe08e, bytes.fromhex("b8 10 00 00 00 8e d8 8e c0 8e d0 8e e0 8e e8 "
                                     "bc 00 00 20 00 0f 01 1d") + pack("<I", sym["idt32_ptr"]))
    for v in range(32):
        handler = {3: "overflow", 6: "panic"}.get(v, "fault")
        expect(sym["idt"] + v * 16, pack("<4HQ", sym[handler] & 65535, 24, 0x8e00, 65535, 0))
        expect(sym["idt32"] + v * 8, pack("<4H", sym["failed"] & 65535, 8, 0x8e00, 65535))
    expect(sym["idt_ptr"], pack("<HQ", 511, sym["idt"]))
    expect(sym["idt32_ptr"], pack("<HI", 255, sym["idt32"]))
    if distro:
        ap = sym["ap32"]
        expect(ap, bytes.fromhex("b8 10 00 00 00 8e d8 8e c0 8e d0 b8 01 00 00 00 "
                                 "0f a2 c1 eb 18 85 db 0f 84") + pack("<i", sym["failed"] - ap - 29)
               + bytes.fromhex("83 fb 07 0f 87") + pack("<i", sym["failed"] - ap - 38)
               + bytes.fromhex("c1 e3 0c 8d a3 00 10 06 00 0f 01 1d") + pack("<I", sym["idt32_ptr"]))


def audit(rom, stage, compiler, name):
    vector = ", ".join(map(str, rom[-16:-13]))
    words = ", ".join(map(str, unpack_from("<13I", rom, -STUB)))
    source = stage / f"{name}.rt"
    binary = stage / f"{name}.audit"
    source.write_text(f"""#![targets("x86_64-linux")]
fn main() -> u8 {{
    if !q35_launch::reset({vector}) {{ return 1; }}
    if !q35_launch::manifest(&[{words}], {TOP - len(rom)}) {{ return 2; }}
    let mut i = 0_usize;
    while i < 256 {{
        let id = i as u8;
        if q35_launch::port92(id) != ((id & 254) | 2) {{ return 3; }}
        let top = if i == 0 || i > 7 {{ 0 }} else {{ 0x61000 + (i << 12) }};
        if q35_launch::ap_stack(id) != top {{ return 4; }}
        if i >= 2 && i <= 7 && !q35_launch::stack_order(id - 1, id) {{ return 5; }}
        i += 1;
    }}
    0
}}
""")
    subprocess.run([compiler, "build", "--unproved", "--baseline", "--crate-name", "audit",
                    "--output", binary, "--library-crates", "core", f"core={stage}/core.rti",
                    f"q35_launch={stage}/q35_launch.rti", f"audit={source},core,q35_launch"],
                   check=True, cwd=Path(__file__).resolve().parents[2] / "rattle")
    subprocess.run([binary], check=True, timeout=10)
    return source, binary


def check(out, stage, compiler, name, stub, distro):
    path = out / (name + ".rom")
    rom = path.read_bytes()
    elf = out / "boot.elf"
    loader = out / (stub + ".elf")
    raw = out / (stub + ".bin")
    if rom != image(raw.read_bytes(), elf.read_bytes(), 16 << 20):
        raise ValueError("packed ROM differs from stage and stub")
    instructions(rom, symbols(loader), distro)
    source, binary = audit(rom, stage, compiler, name)
    files = [compiler, stage / "checked.sha256", stage / "q35_launch.rto", source, binary,
             elf, loader, raw, path]
    hashes = {p.name: digest(p) for p in files}
    evidence = path.with_suffix(".rom.evidence.json")
    evidence.write_text(json.dumps({"sha256": hashes, "scope": "Q35 launch tests only"}, indent=2) + "\n")
    print(f"Launch checks passed for {path.name} {hashes[path.name]}")


if __name__ == "__main__":
    out, stage, compiler = map(Path, sys.argv[1:4])
    check(out, stage, compiler, *sys.argv[4:6], sys.argv[6] == "distro")
