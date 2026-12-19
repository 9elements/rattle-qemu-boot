#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail

cd "$1"
mem=${RAM_GIB:-32}
cpus=${CPUS:-4}
if [[ ! $mem =~ ^(4|8|16|32|64|128)$ || ! $cpus =~ ^[2-8]$ ]]; then
    echo "Expected RAM_GIB=4, 8, 16, 32, 64 or 128 and CPUS=2 through 8" >&2
    exit 2
fi
python3 - "$mem" "${2:-normal}" <<'PY'
from pathlib import Path
import struct
import sys
cmd = b"earlycon=uart8250,io,0x3f8,115200n8 console=ttyS0,115200n8 root=/dev/vda rootfstype=ext4 rw rootwait panic=-1"
if sys.argv[2] == "fwts":
    cmd += b" iomem=relaxed"
header = struct.pack("<4sHHIIQ", b"RTQ1", 2, len(cmd), Path("vmlinuz").stat().st_size, 0, int(sys.argv[1]) << 30)
Path("boot.cfg").write_bytes(header + cmd)
PY
args=(
    -machine "q35,smm=off,hpet=off,vmport=off,smbios-entry-point-type=64,max-ram-below-4g=2G"
    -global ICH9-LPC.disable_s3=1 -global ICH9-LPC.disable_s4=1
    -accel kvm -cpu host -smp "$cpus,sockets=1,cores=$cpus,threads=1" -m "${mem}G"
    -nodefaults -display none -monitor none -no-reboot
    -bios boot.rom -debugcon file:actual -device "isa-debug-exit,iobase=0xf4,iosize=0x04"
    -chardev "stdio,id=com1,signal=off" -serial chardev:com1
    -fw_cfg "name=opt/rattle/boot,file=boot.cfg" -fw_cfg "name=opt/rattle/kernel,file=vmlinuz"
    -smbios "type=0,vendor=Rattle,version=0.1,date=12/20/2026,release=0.1"
    -smbios "type=1,manufacturer=Rattle,product=Q35,version=1.0,serial=Q35-1"
)
if [[ ${2:-} != no-disk ]]; then
    args+=(-drive "file=root.ext4,format=raw,if=none,id=root"
           -device "virtio-blk-pci,drive=root,disable-legacy=on")
fi
printf '%q ' qemu-system-x86_64 "${args[@]}" > ./command
exec qemu-system-x86_64 "${args[@]}"
