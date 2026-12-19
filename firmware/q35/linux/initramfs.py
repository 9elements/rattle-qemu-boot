#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Build a deterministic newc archive without host root or device files."""

import stat
import sys
from pathlib import Path


def archive(busybox, init):
    image = bytearray()
    inode = 0

    def append(blob):
        image.extend(blob)
        image.extend(bytes(-len(image) % 4))

    def entry(name, mode, data=b"", major=0, minor=0):
        nonlocal inode
        inode += 1
        fields = (inode, mode, 0, 0, 1, 0, len(data), 0, 0, major, minor, len(name) + 1, 0)
        header = "070701" + "".join(f"{value:08x}" for value in fields)
        append(header.encode() + name.encode() + b"\0")
        append(data)

    for name in ("bin", "dev", "proc", "root", "sys", "tmp"):
        entry(name, stat.S_IFDIR | 0o755)
    entry("dev/console", stat.S_IFCHR | 0o600, major=5, minor=1)
    entry("dev/null", stat.S_IFCHR | 0o666, major=1, minor=3)
    entry("bin/busybox", stat.S_IFREG | 0o755, busybox)
    entry("bin/sh", stat.S_IFLNK | 0o777, b"busybox")
    entry("init", stat.S_IFREG | 0o755, init)
    entry("TRAILER!!!", 0)
    image.extend(bytes(-len(image) % 512))
    return image


if __name__ == "__main__":
    init = Path(__file__).with_name("init").read_bytes()
    Path(sys.argv[2]).write_bytes(archive(Path(sys.argv[1]).read_bytes(), init))
