#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail

mkdir -p "$1"
out=$(realpath "$1")
src=$(cd "$(dirname "$0")" && pwd)
cd "$src/../../../rattle"
compiler=$(realpath "${RATTLE:-build/rattle}")
stage=$(mktemp -d "$out/inputs.XXXXXXXX")
python3 "$src/../checked.py" "$stage" "$compiler"
inputs=("q35_ranges=$stage/q35_ranges.rti" "q35_launch=$stage/q35_launch.rti" "q35_memory=$stage/q35_memory.rti" "boot=$src/main.rt,core,q35_ranges,q35_launch,q35_memory")
flags=()
stack=1048576
if [[ ${2:-} == distro ]]; then
    dist=$src/../distro
    # Reserve 4 KiB above the stage stack for the assembly service frames.
    stack=1044480
    inputs=("q35_ranges=$stage/q35_ranges.rti" "q35_launch=$stage/q35_launch.rti" "q35_memory=$stage/q35_memory.rti" "q35_io=$stage/q35_io.rti" "q35_sha=$stage/q35_sha.rti" "linux=$src/main.rt,core,q35_ranges,q35_launch,q35_memory" "boot=$dist/main.rt,core,linux,q35_ranges,q35_io,q35_sha,q35_memory")
    flags=(-DDISTRO "-Wa,-I$out")
    [[ $(stat -c %s "$out/kernel.pin") == 44 ]] || { echo "Invalid kernel.pin" >&2; exit 1; }
    sha256sum "$dist"/{main.rt,platform.S,block.S} "$out/kernel.pin"
fi
sha256sum "$compiler" "$src"/{main.rt,fw_cfg.S} "$src"/../{reset.S,rom.ld,pack.py,launch.py}
(
    set -x
    "$compiler" build --unproved --baseline --firmware-q35 \
        --stack-size "$stack" --table-space 1048576 --crate-name boot \
        --output "$out/boot.elf" --library-crates core \
        "core=$stage/core.rti" "${inputs[@]}"
)
objdump -d -Mintel "$out/boot.elf" > "$out/boot.dis"
readelf -hlWr "$out/boot.elf" > "$out/boot.readelf"
if grep -E '[[:space:]](syscall|sysenter|int[[:space:]]+0x80)\b' "$out/boot.dis"; then
    echo "Unexpected OS entry in firmware" >&2
    exit 1
fi
grep -E 'call[[:space:]]+.*<boot::main>' "$out/boot.dis"
if [[ ${2:-} == distro ]]; then
    for symbol in q35_ranges::{within,link,memory_map,setup} q35_memory::graph q35_sha::{matches,digest,rounds} q35_io::{bar,request,pci}; do
        grep -E "call[[:space:]]+.*<$symbol>" "$out/boot.dis"
    done
fi
for symbol in q35_launch::{profile,reset,layout,mappings,tree,handoff} q35_memory::validate; do
    grep -E "call[[:space:]]+.*<$symbol>" "$out/boot.dis"
done
cd "$src/.."
if [[ ${3:-} == diagnose ]]; then
    gcc -c -DLINUX_BOOT -DDIAGNOSTIC "${flags[@]}" reset.S -o "$out/diagnostic.o"
    ld -T rom.ld -o "$out/diagnostic.elf" "$out/diagnostic.o"
    objcopy -O binary --gap-fill 0xff "$out/diagnostic.elf" "$out/diagnostic.bin"
    python3 pack.py --linux "$out/diagnostic.bin" "$out/diagnostic.rom" --elf "$out/boot.elf"
    python3 -B launch.py "$out" "$stage" "$compiler" diagnostic diagnostic "${2:-}"
    sha256sum "$out/diagnostic.rom"
fi
gcc -c -DLINUX_BOOT "${flags[@]}" reset.S -o "$out/loader.o"
ld -T rom.ld -o "$out/loader.elf" "$out/loader.o"
objcopy -O binary --gap-fill 0xff "$out/loader.elf" "$out/loader.bin"
objdump -d -Mintel --disassemble=enter_linux "$out/loader.elf" > "$out/enter_linux.dis"
python3 pack.py --linux "$out/loader.bin" "$out/boot.rom" --elf "$out/boot.elf"
python3 -B launch.py "$out" "$stage" "$compiler" boot loader "${2:-}"
if [[ ${3:-} == diagnose || ${3:-} == test ]]; then
    python3 -B launch-test.py "$out" "$stage" "$compiler"
    (
        cd "$src/../../../rattle"
        "$compiler" build --unproved --baseline --crate-name tables --output "$stage/tables" \
            --library-crates core "core=$stage/core.rti" "q35_ranges=$stage/q35_ranges.rti" \
            "q35_memory=$stage/q35_memory.rti" "tables=$src/../table-test.rt,core,q35_ranges,q35_memory"
        timeout 10 "$stage/tables"
        echo 'Passed 1331 checksum cases, SMBIOS and E820 controls'
    )
fi
sha256sum "$out/boot.rom"
