#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail

rom=$1 expected=$2 log=$3
mkdir -p "$log"
rc=0
timeout --kill-after=2s 10s qemu-system-x86_64 \
    -machine q35 -accel tcg -cpu max -smp 1 -m 256M \
    -nodefaults -display none -monitor none -serial none -no-reboot \
    -bios "$rom" -debugcon "file:$log/actual" \
    -device isa-debug-exit,iobase=0xf4,iosize=0x04 \
    -d in_asm -D "$log/trace" 2>"$log/qemu.stderr" || rc=$?
echo "$rc" > "$log/status"
printf '%s exited with %s\n' "$rom" "$rc"
if [[ $rc != "${4:-33}" ]]; then
    cat "$log/qemu.stderr" >&2
    exit 1
fi
printf '%s' "$expected" > "$log/expected"
cmp "$log/expected" "$log/actual"
od -An -tx1 "$log/actual"
sha256sum "$rom"
