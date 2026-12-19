#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail

out=$1
mkdir -p "$out/packages"

extract() {
    local path=$1 snapshot=$2 sha256=$3 member=$4 output=$5
    local file="$out/packages/${path##*/}"
    if [[ ! -f $file ]]; then
        local options=(-fsSL --retry 2 --connect-timeout 15 --max-time 180 -o "$file.part")
        curl "${options[@]}" "https://deb.debian.org/debian/pool/main/$path" ||
            curl "${options[@]}" "https://snapshot.debian.org/file/$snapshot"
        printf '%s  %s\n' "$sha256" "$file.part" | sha256sum --check
        mv "$file.part" "$file"
    else
        printf '%s  %s\n' "$sha256" "$file" | sha256sum --check
    fi
    ar p "$file" data.tar.xz | tar -xJO -f - "$member" > "$out/$output"
}

if [[ -n ${KERNEL:-} ]]; then
    cp "$KERNEL" "$out/vmlinuz"
else
    extract l/linux-signed-amd64/linux-image-6.12.117+deb13-cloud-amd64_6.12.117-1_amd64.deb \
        5118d1106bc12032a5559bf97c3e87c1a9769205 \
        e9893e5295d0549b8852611f12a4b8b5f6cc4b8128dcc2086b9847793b904ab7 \
        ./boot/vmlinuz-6.12.117+deb13-cloud-amd64 vmlinuz
fi
extract b/busybox/busybox-static_1.37.0-6+b10_amd64.deb \
    afa4329aa936ba0a192a252fd84058155fed21ee \
    70bc72272e4bd964482eda7414864ba307c0aabc703977d7c5a37f140e710d00 \
    ./usr/bin/busybox busybox
