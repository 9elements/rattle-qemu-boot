#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail

mkdir -p "$1"
out=$(realpath "$1")
cd "$(dirname "$0")"
assemble() {
    local name=$1
    shift
    gcc -c "$@" reset.S -o "$out/$name.o"
    ld -T rom.ld -o "$out/$name.elf" "$out/$name.o"
    objcopy -O binary --gap-fill 0xff "$out/$name.elf" "$out/$name.bin"
    local elf=$out/$name.elf
    local pm lm data
    pm=$(nm "$elf" | awk '$3 == "protected" {print "0x" $1}')
    lm=$(nm "$elf" | awk '$3 == "long_mode" {print "0x" $1}')
    data=$(nm "$elf" | awk '$3 == "mxcsr" {print "0x" $1}')
    {
        objdump -mi8086 -Mintel -d -j .reset --stop-address=0xfffffff3 "$elf"
        objdump -mi8086 -Mintel -j .boot --disassemble=start16 "$elf"
        objdump -mi386 -Mintel -d --start-address="$pm" --stop-address="$lm" "$elf"
        objdump -Mintel -d --start-address="$lm" --stop-address="$data" "$elf"
    } > "$out/$name.dis"
}
assemble control -DCONTROL
assemble loader
python3 pack.py "$out/control.bin" "$out/control.rom"
./check.sh "$out/control.rom" A "$out/control"
