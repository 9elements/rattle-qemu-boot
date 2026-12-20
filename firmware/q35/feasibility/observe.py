#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Check sampled TCG registers and port instructions for the pinned tiny image."""

from pathlib import Path
import re

trace = Path("exact.log").read_text()
samples = iter(re.split(r"(?m)^----------------\n", trace))


def expect(pc, opcode, **registers):
    for frame in samples:
        if not re.search(rf"(?m)^0x{pc:08x}: +{opcode} +", frame):
            continue
        for name, value in registers.items():
            field = re.search(rf"\b{name}=([0-9a-f]+)", frame)
            if not field or int(field[1], 16) != value:
                raise SystemExit(f"unexpected {name} at {pc:#x}")
        return frame
    raise SystemExit(f"missing instruction {opcode} at {pc:#x}")


reset = expect(0xfffffff0, "e9 4d e0", EIP=0xfff0, EFL=2, A20=1, CR0=0x60000010,
               CR3=0, CR4=0, EFER=0)
if "CS =f000 ffff0000 " not in reset:
    raise SystemExit("unexpected reset segment")
expect(0xffffe042, "e4 92")
expect(0xffffe044, "24 fe", EAX=0)
expect(0xffffe048, "e6 92", EAX=2)
expect(0x203050, "48 83 ec 08", RSP=0x1ffff8)
expect(0x2030c9, "e8 42 ff ff ff", RSP=0x1ffff0)
expect(0x203010, "48 89 6c 24 f8", RSP=0x1fffe8, R15=0x101010, R14=0, RBP=0)
expect(0x20302a, "b8 52 00 00 00")
expect(0x20303f, "c3", RAX=82)
expect(0x2030ce, "48 83 c4 08", RAX=82)
expect(0x2030d2, "c3", RSP=0x1ffff8, RAX=82)
expect(0xffffe2b1, "e6 e9", RSP=0x200000, RAX=82)
expect(0xffffe2b5, "e6 f4", RAX=16)
print("Observed reset, A20 read 0 and write 2, stage, call, return 82, E9=82, F4=16")
