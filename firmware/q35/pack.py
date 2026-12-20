#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Pack a trusted Rattle static PIE below the final Q35 reset area."""

import argparse
from pathlib import Path
from struct import Struct, pack

PAGE = 4096
STUB = 2 * PAGE
BLOCK = 65536
TOP = 1 << 32
BASE = 2 << 20
RAM_END = 256 << 20
ELF = Struct("<16sHHIQQQIHHHHHH")
PHDR = Struct("<IIQQQQQQ")


def segments(elf, limit=RAM_END):
    if len(elf) < ELF.size:
        raise ValueError("truncated ELF header")
    ident, kind, machine, version, entry, offset, _, _, size, stride, count, *_ = ELF.unpack_from(elf)
    if (ident[:7], kind, machine, version) != (b"\x7fELF\x02\x01\x01", 3, 62, 1):
        raise ValueError("expected little-endian x86-64 ET_DYN")
    if size != ELF.size or stride != PHDR.size or not size <= offset <= len(elf) - stride * count:
        raise ValueError("invalid program header table")

    loads = []
    end = BASE
    for i in range(count):
        tag, flags, src, addr, _, filesz, memsz, align = PHDR.unpack_from(elf, offset + i * stride)
        if tag == 3:
            raise ValueError("PT_INTERP requires an OS")
        if tag != 1:
            continue
        dest = BASE + addr
        if align < PAGE or align & (align - 1) or (dest - src) % align or dest % PAGE:
            raise ValueError("bad PT_LOAD alignment")
        if filesz > memsz or src + filesz > len(elf) or not memsz:
            raise ValueError("invalid PT_LOAD size or file range")
        if dest < end or dest + memsz > RAM_END:
            raise ValueError("PT_LOAD overlaps or exceeds guest RAM")
        if dest + memsz > limit:
            raise ValueError("PT_LOAD overlaps the kernel workspace")
        end = dest + memsz
        loads.append((flags, dest, filesz, memsz, src))
    if [s[0] for s in loads] != [4, 5, 6]:
        raise ValueError("expected R, RX, RW load segments in address order")
    _, code, length, _, _ = loads[1]
    if loads[0][1] != BASE or loads[2][1] > BASE + (2 << 20):
        raise ValueError("read-only segments must fit the split stage mapping")
    if not code <= BASE + entry < code + length:
        raise ValueError("entry outside file-backed executable segment")
    return BASE + entry, loads


def image(stub, elf=None, limit=RAM_END):
    if len(stub) != STUB or stub[:64] != bytes(64) or stub[-16] != 0xe9:
        raise ValueError("expected a reset page with an empty manifest and near jump")
    entry, loads = (0, []) if elf is None else segments(elf, limit)
    size = STUB + sum(s[2] for s in loads)
    size = (size + BLOCK - 1) // BLOCK * BLOCK
    if size > 16 << 20:
        raise ValueError("exceeds prototype's 16 MiB ROM budget")
    payload = bytearray()
    manifest = bytearray(pack("<I", entry))
    for _, dest, filesz, memsz, offset in loads:
        source = TOP - size + len(payload)
        manifest += pack("<IIII", source, dest, filesz, memsz)
        payload += elf[offset:offset + filesz]
        print(f"load {source:#010x} -> {dest:#010x} file={filesz} memory={memsz}")
    print(f"entry={entry:#010x} ROM={size}")
    return payload.ljust(size - STUB, b"\xff") + manifest + stub[len(manifest):]


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("stub", type=Path)
    parser.add_argument("rom", type=Path)
    parser.add_argument("--elf", type=Path, help="omit only for the assembly control")
    parser.add_argument("--linux", action="store_true", help="keep the stage below the kernel at 16 MiB")
    args = parser.parse_args()
    try:
        limit = 16 << 20 if args.linux else RAM_END
        args.rom.write_bytes(image(args.stub.read_bytes(), args.elf and args.elf.read_bytes(), limit))
    except ValueError as error:
        parser.error(str(error))
