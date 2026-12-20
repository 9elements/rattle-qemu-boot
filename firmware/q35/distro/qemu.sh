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
case ${NETWORK:-isolated} in
    isolated) net=user,id=lan,restrict=on ;;
    nat) net=user,id=lan ;;
    *) echo "Use NETWORK=isolated or NETWORK=nat" >&2; exit 2 ;;
esac
rom=boot.rom
if [[ ${2:-} == diagnostic ]]; then rom=diagnostic.rom; fi
disk=root.ext4
case ${2:-} in
    short-disk) disk=short.raw ;;
    normal|strict|diagnostic) net+=,tftp=tftp ;;
esac
args=(
    -machine "q35,smm=off,hpet=on,vmport=off,smbios-entry-point-type=64,max-ram-below-4g=2G"
    -global ICH9-LPC.disable_s3=1 -global ICH9-LPC.disable_s4=1
    -accel kvm -cpu host -smp "$cpus,sockets=1,cores=$cpus,threads=1" -m "${mem}G"
    -nodefaults -display none -monitor none -no-reboot
    -bios "$rom" -debugcon file:actual -device "isa-debug-exit,iobase=0xf4,iosize=0x04"
    -chardev "stdio,id=com1,signal=off" -serial chardev:com1
    -netdev "$net" -device "virtio-net-pci,netdev=lan,addr=2,disable-legacy=on,romfile="
    -smbios "type=0,vendor=Rattle,version=0.1,date=12/20/2026,release=0.1"
    -smbios "type=1,manufacturer=Rattle,product=Q35,version=1.0,serial=Q35-1"
)
if [[ ${2:-} != no-disk ]]; then
    args+=(-drive "file=$disk,format=raw,if=none,id=root"
           -device "virtio-blk-pci,drive=root,disable-legacy=on,addr=1")
fi
printf '%q ' qemu-system-x86_64 "${args[@]}" > ./command
exec qemu-system-x86_64 "${args[@]}"
