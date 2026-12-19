#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail

src=$(cd "$(dirname "$0")" && pwd)
mode=${1:-test}
out=${2:-"$src/../../../../rattle-q35-artifacts/distro/run"}
export CPUS=${CPUS:-4} RAM_GIB=${RAM_GIB:-32}
case "$mode" in
    test|shell|fwts-shell) ;;
    *) echo "Usage: $0 [test|shell|fwts-shell] [output-directory]" >&2; exit 2 ;;
esac
mkdir -p "$out"
out=$(realpath "$out")
exec 9>"$out/.lock"
flock -n 9 || { echo "Guest directory already in use: $out" >&2; exit 1; }
[[ -r /dev/kvm && -w /dev/kvm ]] || { echo "This profile needs KVM" >&2; exit 1; }
if [[ ! -f $out/root.ext4 || ! -f $out/vmlinuz ]]; then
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
    sha256sum "$out/vmlinuz"
    "$src/../linux/build.sh" "$out" distro
} 2>&1 | tee "$out/build.log"
case "$mode" in
    shell) exec "$src/qemu.sh" "$out" normal ;;
    fwts-shell) exec "$src/qemu.sh" "$out" fwts ;;
esac

# A private copy keeps the interactive disk intact, including on test timeouts.
run=$(mktemp -d "$out/check.XXXXXXXX")
echo "Test artifacts in $run"
cp "$out"/{boot.rom,vmlinuz} "$run/"
cp --sparse=always --reflink=auto "$out/root.ext4" "$run/"
python3 -u "$src/test.py" "$run" | tee "$run/results.log"
e2fsck -fn "$run/root.ext4" > "$run/e2fsck.log"
rm "$run"/{root.ext4,vmlinuz}
echo "Distribution boot and FWTS passed. Results in $run"
