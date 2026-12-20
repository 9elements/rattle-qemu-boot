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
    "$src/build.sh" "$out" linux "$mode"
    if [[ $mode == test ]]; then
        for fault in RWX RAM; do
            gcc -c -DLINUX_BOOT "-DFAULT_$fault" "$src/../reset.S" -o "$out/$fault.o"
            ld -T "$src/../rom.ld" -o "$out/$fault.elf" "$out/$fault.o"
            objcopy -O binary --gap-fill 0xff "$out/$fault.elf" "$out/$fault.bin"
            python3 "$src/../pack.py" --linux "$out/$fault.bin" "$out/$fault.rom" --elf "$out/boot.elf"
        done
    fi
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
