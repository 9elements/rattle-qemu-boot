#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Compare the exact firmware module to hashlib across the SHA-256 padding boundaries."""

import hashlib
import os
from pathlib import Path
import subprocess
import sys

src = Path(__file__).resolve().parent
cwd = src.parents[2] / "rattle"
out = Path(sys.argv[1]).resolve()
stage = out / "objects"
stage.mkdir(exist_ok=True)
compiler = Path(os.environ.get("RATTLE", "build/rattle"))
subprocess.run([sys.executable, src.parent / "checked.py", stage, compiler], cwd=cwd, check=True)
main = out / "vectors.rt"
sizes = [0, 1, 3, 55, 56, 63, 64, 65, 119, 120, 127, 128, 129, 183, 184, 191, 192, 255, 256, 511, 512, 1024]
with main.open("w") as program:
    print('use q35_sha::matches;\nfn main() -> u8 {', file=program)
    for i, size in enumerate(sizes):
        message = b'abc' if size == 3 else bytes(n % 251 for n in range(size))
        expected = hashlib.sha256(message).digest()
        print(f'if !matches(&{list(message)}, &{list(expected)}) {{ return {i + 1}; }}', file=program)
    print('if matches(b"abc", &[0; 32]) { return 100; }\n0\n}', file=program)

binary = out / "vectors"
subprocess.run([os.environ.get("RATTLE", "build/rattle"), "build", "--unproved", "--baseline",
                "--crate-name", "vectors", "--output", binary, "--library-crates", "core",
                f"core={stage}/core.rti", f"q35_sha={stage}/q35_sha.rti",
                f"vectors={main},core,q35_sha"], cwd=cwd, check=True)
subprocess.run([binary], check=True)
print(f"Rattle SHA-256 matched hashlib on {len(sizes)} messages and rejected a wrong digest")
