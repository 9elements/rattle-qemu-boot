#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail

src=$(cd "$(dirname "$0")" && pwd)
root=$(realpath "$src/../..")
out=${1:-"$root/../rattle-q35-artifacts/run"}
mkdir -p "$out"
out=$(realpath "$out")
cd "$root/rattle"
compiler=$(realpath "${RATTLE:-build/rattle}")
{
    git rev-parse HEAD
    git status --short
    qemu-system-x86_64 --version
    gcc --version | head -1
    ld --version | head -1
    python3 --version
    sha256sum "$compiler" "$src"/{R,T}.rt
} | tee "$out/versions.log"

"$src/loader.sh" "$out" | tee "$out/loader.log"
cmp <(sed "s/b'R'/b'T'/" "$src/R.rt") "$src/T.rt"

build_stage() {
    local input=$1 tables=$2 name=$3 stack=${4:-1048576}
    local elf=$out/$name.elf
    sha256sum "$compiler" "$input"
    (
        set -x
        "$compiler" build --unproved --baseline --firmware-q35 \
            --stack-size "$stack" --table-space "$tables" \
            --crate-name probe --output "$elf" --library-crates core \
            core=library/core/src/lib.rt "probe=$input,core"
    )
    readelf -hlWr "$elf" > "$out/$name.readelf"
    objdump -d -Mintel "$elf" > "$out/$name.dis"
    nm -n "$elf" > "$out/$name.nm"
    if grep -E '[[:space:]](syscall|sysenter|int[[:space:]]+0x80)\b' "$out/$name.dis"; then
        echo "Unexpected OS entry in $elf" >&2
        exit 1
    fi
    grep -E 'call[[:space:]]+.*<probe::main>' "$out/$name.dis"
}

for letter in R T; do
    name=rattle-$letter
    {
        build_stage "$src/$letter.rt" 1048576 "$name"
        objcopy -O binary --only-section=.text "$out/$name.elf" "$out/$name.text"
        python3 "$src/pack.py" "$out/loader.bin" "$out/$name.rom" --elf "$out/$name.elf"
        "$src/check.sh" "$out/$name.rom" "$letter" "$out/$name"
    } 2>&1 | tee "$out/$name.log"
done

# Only the immediate in main changes in .text. The ELF build ID also changes outside it.
cmp <(tail -c 8192 "$out/rattle-R.rom") <(tail -c 8192 "$out/rattle-T.rom")
python3 - "$out/rattle-R.text" "$out/rattle-T.text" <<'PYTHON'
import sys
from pathlib import Path
a, b = [Path(p).read_bytes() for p in sys.argv[1:]]
if len(a) != len(b) or [(x, y) for x, y in zip(a, b) if x != y] != [(ord('R'), ord('T'))]:
    sys.exit("expected exactly one R to T change in .text")
PYTHON

if "$src/check.sh" "$out/rattle-R.rom" T "$out/wrong" > "$out/wrong.log" 2>&1; then
    echo "Harness accepted wrong expected byte" >&2
    exit 1
fi
grep -qx 33 "$out/wrong/status"
cmp "$out/rattle-R/actual" "$out/wrong/actual"

echo 'fn main() -> u8 { panic!() }' > "$out/panic.rt"
printf '%s\n' 'fn recurse() -> u8 { recurse() }' 'fn main() -> u8 { recurse() }' > "$out/overflow.rt"
for failure in panic overflow; do
    status=35
    if [[ $failure == panic ]]; then status=37; fi
    {
        build_stage "$out/$failure.rt" 1048576 "$failure" 8192
        python3 "$src/pack.py" "$out/loader.bin" "$out/$failure.rom" --elf "$out/$failure.elf"
        "$src/check.sh" "$out/$failure.rom" "" "$out/$failure" "$status"
    } 2>&1 | tee "$out/$failure.log"
done

build_stage "$src/R.rt" 268435456 oversized > "$out/oversized.log" 2>&1
if python3 "$src/pack.py" "$out/loader.bin" "$out/oversized.rom" --elf "$out/oversized.elf" \
        >> "$out/oversized.log" 2>&1; then
    echo "Packer accepted oversized ELF" >&2
    exit 1
fi
grep -F 'exceeds guest RAM' "$out/oversized.log"

build_stage "$src/R.rt" 16777216 overlap > "$out/overlap.log" 2>&1
if python3 "$src/pack.py" --linux "$out/loader.bin" "$out/overlap.rom" --elf "$out/overlap.elf" \
        >> "$out/overlap.log" 2>&1; then
    echo "Packer accepted a stage in the kernel workspace" >&2
    exit 1
fi
grep -F 'overlaps the kernel workspace' "$out/overlap.log"

reject() {
    local test=$1
    shift
    if "$compiler" "$@" --firmware-q35 --crate-name probe --output "$out/rejected" \
            </dev/null > "$out/reject-$test.log" 2>&1; then
        echo "Accepted incompatible arguments: $*" >&2
        exit 1
    fi
    grep -E 'error: .--firmware-q35.' "$out/reject-$test.log"
}
reject verdict verdict
reject link link --unproved
reject proved build --baseline
reject image build --unproved --baseline --image missing
reject incremental build --unproved --baseline --incremental
reject watch build --unproved --baseline --watch
reject dev build --unproved
reject o3 build --unproved -O3
reject stack build --unproved --baseline --stack-size 1048577
reject reserve build --unproved --baseline --stack-size 4112
"$src/faults.sh" "$out" > "$out/faults.log" 2>&1 || { tail -12 "$out/faults.log"; exit 1; }
echo "Q35 tests passed. Artifacts in $out"
