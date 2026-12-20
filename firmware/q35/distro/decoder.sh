#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
# Keep the RPM's test engine and all checks. Rebuild only its pinned AML disassembler.
set -euo pipefail

src=$(cd "$(dirname "$0")" && pwd)
rev=b7c224c5c9950a7080a8023e8fb45abde2fdaa54
key=$(sha256sum "$src/fwts-iasl.patch" | cut -d' ' -f1)
out=$(realpath "$1")/iasl-$rev-$key
if [[ ! -s $out/libfwtsiasl.so.1 ]]; then
    mkdir -p "$out"
    tmp=$(mktemp -d "$out/build.XXXXXXXX")
    trap 'rm -rf -- "$tmp"' EXIT
    (
        git clone --depth 1 --branch V26.07.00 https://github.com/fwts/fwts.git "$tmp/fwts"
        cd "$tmp/fwts"
        [[ $(git rev-parse HEAD) == "$rev" ]] || exit 1
        git apply "$src/fwts-iasl.patch"
        autoreconf -fi
        ./configure
        make -C src/libfwtsiasl -j4
        strip -o "$tmp/libfwtsiasl.so.1" src/libfwtsiasl/.libs/libfwtsiasl.so.1
        mv "$tmp/libfwtsiasl.so.1" "$out/"
    ) > "$out/build.log" 2>&1
fi
echo "$out/libfwtsiasl.so.1"
