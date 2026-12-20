#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail

out=$(realpath "$1")
cd "$(dirname "$0")"
fault() {
    local name=$1 status=$2
    shift 2
    local prefix="$out/$name"
    gcc -c "$@" reset.S -o "$prefix.o"
    ld -T rom.ld -o "$prefix.elf" "$prefix.o"
    objcopy -O binary --gap-fill 0xff "$prefix.elf" "$prefix.bin"
    python3 pack.py "$prefix.bin" "$prefix.rom" --elf "$out/rattle-R.elf"
    ./check.sh "$prefix.rom" "" "$prefix" "$status"
}
fault protected 39 -DFAULT32
fault stack-nx 41 -DFAULT_NX
fault text-write 41 -DFAULT_TEXT
for vector in {0..31}; do
    case "$vector" in
        3) status=35 ;;
        6) status=37 ;;
        *) status=41 ;;
    esac
    fault "gate-$vector" "$status" "-DFAULT_VECTOR=$vector"
done
