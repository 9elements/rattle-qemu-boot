#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Provision a ROM input once from a trusted ext4 image and a reference kernel."""

import hashlib
import re
from pathlib import Path
import struct
import subprocess
import sys


def provision(root, reference):
    size = reference.stat().st_size
    if not 4096 <= size <= 64 << 20:
        raise ValueError("kernel outside staging budget")
    info = subprocess.check_output(["debugfs", "-R", "stat /boot/vmlinuz", root])
    measured = re.search(rb"\bSize:\s+(\d+)", info)
    if not measured or int(measured[1]) != size or b"Type: regular" not in info:
        raise ValueError("kernel file metadata differs from reference")
    raw = subprocess.check_output(["debugfs", "-R", "blocks /boot/vmlinuz", root])
    blocks = [int(x) for x in raw.split()]
    count = (size + 4095) // 4096
    if len(blocks) != count or blocks[0] == 0 or blocks != list(range(blocks[0], blocks[0] + count)):
        raise ValueError("/boot/vmlinuz must be contiguous on a 4 KiB ext4 filesystem")
    offset = blocks[0] * 4096
    if offset + count * 4096 > root.stat().st_size:
        raise ValueError("kernel exceeds disk")
    data = reference.read_bytes()
    with root.open("rb") as disk:
        disk.seek(offset)
        if disk.read(size) != data:
            raise ValueError("extent differs from reference kernel")
    digest = hashlib.sha256(data).digest()
    print(f"Kernel LBA {offset // 512}, {size} bytes, SHA-256 {digest.hex()}")
    return struct.pack("<QI32s", offset // 512, size, digest)


if __name__ == "__main__":
    folder = Path(sys.argv[1])
    record = provision(folder / "root.ext4", folder / "vmlinuz")
    with (folder / "kernel.pin").open("xb") as pin:
        pin.write(record)
