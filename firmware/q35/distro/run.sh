#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail

src=$(cd "$(dirname "$0")" && pwd)
mode=${1:-test}
out=${2:-"$src/../../../../rattle-q35-artifacts/disk/run"}
export CPUS=${CPUS:-4} RAM_GIB=${RAM_GIB:-32}
case "$mode" in
    test|shell|diagnose) ;;
    *) echo "Usage: $0 [test|shell|diagnose] [output-directory]" >&2; exit 2 ;;
esac
mkdir -p "$out"
out=$(realpath "$out")
exec 9>"$out/.lock"
flock -n 9 || { echo "Guest directory already in use: $out" >&2; exit 1; }
[[ -r /dev/kvm && -w /dev/kvm ]] || { echo "This profile needs KVM" >&2; exit 1; }
if [[ ! -f $out/root.ext4 ]]; then
    echo "Preparing Fedora 44. See $out/image.log"
    "$src/image.sh" "$out" > "$out/image.log" 2>&1 || { tail -20 "$out/image.log"; exit 1; }
fi
{
    git -C "$src" rev-parse HEAD
    git -C "$src" status --short
    qemu-system-x86_64 --version
    gcc --version | head -1
    ld --version | head -1
    python3 --version
    (cd "$src/../../../rattle" && bazel build --show_result=0 //firmware/q35:checked)
    "$src/../linux/build.sh" "$out" distro "$mode"
} 2>&1 | tee "$out/build.log"
if [[ $mode == shell ]]; then
    exec "$src/qemu.sh" "$out" shell
fi

export NETWORK=isolated
run=$(mktemp -d "$out/check.XXXXXXXX")
echo "Test artifacts in $run"
python3 "$src/check-hash.py" "$run"
python3 -u "$src/boundaries.py" "$out" "$run/boundaries" | tee "$run/boundaries.log"
decoder=$("$src/decoder.sh" "$out")
cp "$decoder" "$run/libfwtsiasl.so.1"
sha256sum "$run/libfwtsiasl.so.1"
cp "$out"/{boot.rom,kernel.pin} "$run/"
if [[ $mode == diagnose ]]; then cp "$out/diagnostic.rom" "$run/"; fi
cp --sparse=always --reflink=auto "$out/root.ext4" "$run/"
cd "$run"
debugfs -w -R 'write libfwtsiasl.so.1 /root/libfwtsiasl.so.1' root.ext4
rc=0
python3 -u "$src/test.py" "$run" "$mode" | tee results.log || rc=$?
e2fsck -fn root.ext4 > e2fsck.log
if [[ $rc -eq 0 || -s strict/fwts.status ]]; then rm root.ext4; fi
echo "Results in $run"
exit "$rc"
