#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
q=$(dirname "$here")
package=experiments/q35_byte
target=//$package:q35_byte
mkdir -p "${1:?pass an output directory outside the checkout}"
out=$(mktemp -d "$(realpath "$1")/probe.XXXXXXXX")
cd "$q/../../rattle"
echo "Evidence in $out"
exec > >(tee "$out/results.log") 2>&1
git rev-parse HEAD
sha256sum build/rattle "$package/src/main.rt" "$here/src/Lib.antt"
qemu-system-x86_64 --version
antt=$PWD/build/cargo/release/antt
"$antt" --version
(cd "$here" && "$antt" report --no-cache src) > "$out/trace.json"
python3 - "$out/trace.json" <<'PYTHON'
import json
import sys

with open(sys.argv[1]) as f:
    report = json.load(f)
trust = report["trust"]
if (report["verdict"] != "accepted" or trust["native_extensions"] != ["nat"]
        or any(trust[key] for key in ("assumed", "on_trust_by_module", "native_warnings", "cached_with_natives"))):
    raise SystemExit("unexpected trust report")
if not any(m["name"] == "Q35Audit" and m["counts"]["admitted"] == 13 for m in report["modules"]):
    raise SystemExit("missing trace declarations")
for module in report["modules"]:
    counts = module["counts"]
    if not (module["kernel_checked"] and module["elaborated_this_run"]
            and sum(counts.values()) == counts["admitted"]):
        raise SystemExit("incomplete or conditional check of " + module["name"])
print("Trace accepted, no holes or axioms, native nat answers", len(trust["native_answers"]),
      "trust.clean", trust["clean"])
PYTHON
bazel build --nofetch --noshow_progress "$target"
stem=bazel-bin/$package/q35_byte
cmp build/rattle bazel-bin/rattle
cmp "$stem" "$stem.verdict"
cp "$stem" "$out/linux.elf"
"$antt" print "$stem.verdict.cache/Program.oantt" > "$out/Program.txt"
grep '^sealed "Program.theorem"' "$out/Program.txt" > "$out/statement"
for name in RattleGuarantees.Verified.IsVerified RattleLinux.SystemCalls.linux_calls \
            RattleLinuxInputs.Inputs.linux_loader Quoted-q35_byte.code Quoted-core.code \
            Rattle-q35_byte-contracts.main-guarantee; do
    grep -Fq "\"$name\"" "$out/statement"
done
rc=0
timeout 10 "$out/linux.elf" || rc=$?
echo "Linux exit $rc"
[[ $rc == 82 ]]

# A different body must fail at the proof of the unchanged postcondition.
scratch=$(mktemp -d experiments/negative-XXXXXXXX)
scratch_dir=$PWD/$scratch
trap 'rm -rf -- "$scratch_dir"' EXIT
cp -r "$package"/{BUILD.bazel,proofs,src} "$scratch/"
sed -i "s/b'R'/b'T'/" "$scratch/src/main.rt"
if bazel build --nofetch --noshow_progress "//$scratch:q35_byte" > "$out/mutation.log" 2>&1; then
    echo "Unexpected verdict for T" >&2
    exit 1
fi
grep -m1 -F 'result ≡ 82⟧ where result = 84' "$out/mutation.log"

args=(--baseline --firmware-q35 --stack-size 1048576 --table-space 1048576
      --crate-name q35_byte --library-crates core core=library/core/src/lib.rt
      "q35_byte=$package/src/main.rt,core")
rc=0
build/rattle build --output "$out/rejected" "${args[@]}" > "$out/rejection.log" 2>&1 || rc=$?
[[ $rc == 1 && ! -e $out/rejected ]]
grep -F "\`--firmware-q35\` requires \`build --unproved --baseline\`" "$out/rejection.log"

# This is a separate compilation. No Linux theorem is supplied to the ROM path.
build/rattle build --unproved --output "$out/stage.elf" "${args[@]}"
"$q/loader.sh" "$out"
cd "$out"
for image in linux stage; do
    readelf -hlWr "$image.elf" > "$image.readelf"
    objdump -d -Mintel "$image.elf" > "$image.dis"
    nm -n "$image.elf" > "$image.nm"
done
grep -q -w syscall linux.dis
if grep -Ew 'syscall|sysenter' stage.dis; then exit 1; fi
python3 "$q/pack.py" loader.bin tiny.rom --elf stage.elf
"$q/check.sh" tiny.rom R baseline
rc=0
timeout --kill-after=2s 10s qemu-system-x86_64 \
    -machine q35 -accel tcg,one-insn-per-tb=on -cpu max -smp 1 -m 256M \
    -nodefaults -display none -monitor none -serial none -no-reboot \
    -bios tiny.rom -debugcon file:actual -device isa-debug-exit,iobase=0xf4,iosize=0x04 \
    -d in_asm,cpu,nochain -dfilter '0xfffffff0+0x10,0xffffe040+0x10,0x203010+0xd0,0xffffe2b1+0x10' \
    -D exact.log 2>qemu.stderr || rc=$?
echo "$rc" > status
[[ $rc == 33 ]]
cmp actual baseline/expected
python3 "$here/observe.py"
sha256sum linux.elf stage.elf tiny.rom
echo 'c4f5622f619fe4572419136b076261c58973e3e8f4433bf4b187e8da0354eb04  tiny.rom' | sha256sum -c -
