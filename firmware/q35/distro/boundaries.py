#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Exercise the actual Q35 failure paths using disposable storage and loader fixtures."""

import hashlib
import os
from pathlib import Path
import struct
import subprocess
import sys

src = Path(__file__).resolve().parent
firmware = src.parent
pin_format = struct.Struct("<QI32s")


def assemble(path, elf, source, pin):
    (path / "kernel.pin").write_bytes(pin)
    (path / "fixture.s").write_text(source)
    with (path / "build.log").open("w") as log:
        for command in (
            ["gcc", "-c", "fixture.s", "-o", "loader.o"],
            ["ld", "-T", firmware / "rom.ld", "-o", "loader.elf", "loader.o"],
            ["objcopy", "-O", "binary", "--gap-fill", "0xff", "loader.elf", "loader.bin"],
            [sys.executable, firmware / "pack.py", "--linux", "loader.bin", "boot.rom", "--elf", elf],
        ):
            subprocess.run(command, cwd=path, check=True, stdout=log)


def reject(path, capacity, offset, kernel, expected):
    # A sparse device needs only the pinned extent. The original disk is read-only to this test.
    disk = path / "root.ext4"
    with disk.open("xb") as stream:
        stream.truncate(capacity)
        stream.seek(offset)
        stream.write(kernel)
    serial = path / "serial.log"
    with serial.open("wb") as out, (path / "qemu.stderr").open("wb") as err:
        vm = subprocess.run([src / "qemu.sh", path, "fault"], stdin=subprocess.DEVNULL,
                            stdout=out, stderr=err, timeout=30, env=dict(os.environ, NETWORK="isolated"))
    (path / "status").write_text(f"{vm.returncode}\n")
    actual = (path / "actual").read_bytes()
    print(f"{path.name} debugcon={actual.hex()} QEMU exit={vm.returncode}")
    if vm.returncode != 65 or actual != expected or serial.stat().st_size:
        raise SystemExit(f"expected only {expected!r}, exit 65 and no OS serial output in {path}")
    disk.unlink()


def exercise(build, out):
    out.mkdir()
    pin = (build / "kernel.pin").read_bytes()
    lba, size, digest = pin_format.unpack(pin)
    disk = build / "root.ext4"
    capacity = disk.stat().st_size
    offset = 512 * lba
    with disk.open("rb") as stream:
        stream.seek(offset)
        kernel = stream.read(size)
    if len(kernel) != size or hashlib.sha256(kernel).digest() != digest:
        raise SystemExit("fixture source does not match the ROM pin")
    elf = build / "boot.elf"
    source = subprocess.check_output(["gcc", "-E", "-P", "-x", "assembler-with-cpp", "-DLINUX_BOOT",
                                      "-DDISTRO", "reset.S"], cwd=firmware, text=True)
    reference = (build / "boot.rom").read_bytes()
    assemble(out, elf, source, pin)
    if (out / "boot.rom").read_bytes() != reference:
        raise SystemExit("fixture generator failed to reproduce the production ROM")
    hook = "    lfence\n    mov %r9d, MAIL+12"
    if source.count(hook) != 1:
        raise SystemExit("ambiguous response snapshot")
    # Simulate changed DMA-visible memory after a real completion, before the loader reads it.
    final = (size + 131071) // 131072
    responses = {
        "short-read": "subl $512, USED+8(,%rbp,8)",
        "short-final": f"cmpl ${final}, %r9d\n    jne 8f\n    decl USED+8(,%rbp,8)\n8:",
        "no-status-byte": "decl USED+8(,%rbp,8)",
        "excess-length": "incl USED+8(,%rbp,8)",
        "wrong-head": "movl $1, USED+4(,%rbp,8)",
        "io-error": "movb $1, STATUS",
        "self-loop": "movw $0, VRING+14",
        "back-edge": "movw $0, VRING+30",
        "unterminated": "movw $3, VRING+44",
        "changed-lba": "xorl $1, REQUEST+8",
        "wrong-span": "decl VRING+24",
    }
    for name, instruction in responses.items():
        path = out / name
        path.mkdir()
        changed = source.replace(hook, f"    lfence\n    {instruction}\n    mov %r9d, MAIL+12")
        assemble(path, elf, changed, pin)
        reject(path, capacity, offset, kernel, b"D")
    # Pin malformed files only in private fixtures to reach setup() past authentication.
    headers = [
        ("untrusted-header", 0x202, b"Bad!", b"K"),
        ("signature", 0x202, b"Bad!", b"H"),
        ("false-length", 0x1f4, struct.pack("<I", 0xffffffff), b"S"),
        ("false-init-size", 0x260, struct.pack("<I", 512), b"S"),
        ("truncated-header", 0x201, bytes(1), b"S"),
    ]
    for name, position, replacement, expected in headers:
        path = out / name
        path.mkdir()
        image = bytearray(kernel)
        image[position:position + len(replacement)] = replacement
        if image == kernel:
            raise SystemExit(f"ineffective header mutation {name}")
        record = pin if expected == b"K" else pin_format.pack(lba, size, hashlib.sha256(image).digest())
        assemble(path, elf, source, record)
        if reference.count(pin) != 1 or (path / "boot.rom").read_bytes() != reference.replace(pin, record):
            raise SystemExit(f"unexpected change outside the pin in {name}")
        reject(path, capacity, offset, image, expected)


if __name__ == "__main__":
    exercise(Path(sys.argv[1]).resolve(), Path(sys.argv[2]).resolve())
