#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Negative launch checks on copies of the just-built ROM."""

from pathlib import Path
import subprocess
import sys

from launch import STUB, TOP, audit, instructions, symbols

out, stage, compiler = map(Path, sys.argv[1:4])
rom = (out / "boot.rom").read_bytes()
sym = symbols(out / "loader.elf")
distro = "ap32" in sym
cases = [0xffffe045, sym["gdt"] + 13, sym["idt32"] + 7, sym["idt"] + 31 * 16]
if distro:
    cases.append(sym["ap32"] + 40)
for address in cases:
    changed = bytearray(rom)
    changed[address - TOP] ^= 1
    try:
        instructions(changed, sym, distro)
    except ValueError as error:
        print(f"Changed byte at {address:#x} rejected by {error}")
    else:
        sys.exit(f"accepted mutation at {address:#x}")

for name, offset, code in (("bad_vector", -15, 1), ("bad_entry", -STUB, 2)):
    changed = bytearray(rom)
    if name == "bad_entry":
        changed[-STUB:-STUB + 4] = bytes(4)
    else:
        changed[offset] ^= 1
    try:
        audit(changed, stage, compiler, name)
    except subprocess.CalledProcessError as error:
        if error.cmd != [stage / f"{name}.audit"] or error.returncode != code:
            raise
        print(f"{name} rejected with status {code}")
    else:
        sys.exit(f"accepted {name}")
