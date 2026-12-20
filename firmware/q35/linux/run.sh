#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail

src=$(cd "$(dirname "$0")" && pwd)
mode=${1:-test}
if [[ $mode != test && $mode != shell ]]; then
    echo "Usage: $0 [test|shell] [output-directory]" >&2
    exit 2
fi
out=${2:-"$src/../../../../rattle-q35-artifacts/linux/run"}
mkdir -p "$out"
out=$(realpath "$out")
{
    git -C "$src" rev-parse HEAD
    git -C "$src" status --short
    qemu-system-x86_64 --version
    gcc --version | head -1
    ld --version | head -1
    python3 --version
    (cd "$src/../../../rattle" && bazel build --show_result=0 //firmware/q35:checked)
    "$src/build.sh" "$out"
    gcc -c "$src/payload.S" -o "$out/payload.o"
    objcopy -O binary -j .text "$out/payload.o" "$out/payload"
    "$src/packages.sh" "$out"
    python3 "$src/initramfs.py" "$out/busybox" "$out/initrd"
    sha256sum "$out"/{vmlinuz,initrd,busybox,payload}
} 2>&1 | tee "$out/build.log"
cd "$out"
if [[ $mode == shell ]]; then
    exec python3 "$src/qemu.py" shell
fi
python3 "$src/qemu.py" test | tee results.log
echo "Q35 Linux tests passed. Artifacts in $out"
