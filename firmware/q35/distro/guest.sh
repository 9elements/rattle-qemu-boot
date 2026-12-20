#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
# Executed over the guest serial console.
set -euo pipefail
phase=$1 cpus=$2 mem=$3 token=$4 library=$5
cat /etc/fedora-release
uname -srmo
test "$(cat /proc/1/comm)" = systemd
systemctl is-system-running --wait
systemctl --no-pager --failed
test "$(nproc)" -eq "$cpus"
echo "Online CPUs $(cat /sys/devices/system/cpu/online)"
total=$(awk '/^MemTotal:/ {print $2}' /proc/meminfo)
echo "MemTotal $total KiB"
(( total >= mem * 1024 * 1024 * 90 / 100 && total <= mem * 1024 * 1024 ))
cat /proc/mtrr
test "$(cat /sys/class/dmi/id/bios_vendor)" = Rattle
cat /proc/cmdline
if [[ $phase == diagnostic ]]; then
    grep -qw iomem=relaxed /proc/cmdline
elif grep -q iomem=relaxed /proc/cmdline; then
    exit 1
fi
for table in FACP APIC DSDT MCFG HPET; do
    test -s "/sys/firmware/acpi/tables/$table"
done
lspci -nn
test "$(cat /sys/bus/pci/devices/0000:00:01.0/device)" = 0x1042
test "$(cat /sys/bus/pci/devices/0000:00:02.0/device)" = 0x1041
ip -br address show eth0
ping -c 2 -W 2 10.0.2.2
python3 - "$token" <<'PY'
import socket
import sys
with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
    sock.settimeout(4)
    sock.sendto(b"\x00\x01challenge\x00octet\x00", ("10.0.2.2", 69))
    data, peer = sock.recvfrom(1024)
    if peer[0] != "10.0.2.2" or data != b"\x00\x03\x00\x01" + sys.argv[1].encode():
        sys.exit("TFTP challenge mismatch")
    sock.sendto(b"\x00\x04\x00\x01", peer)
print("VirtIO network challenge verified")
PY
test "$(findmnt -rno MAJ:MIN -T /)" = "$(cat /sys/block/vda/dev)"
test "$(findmnt -rno FSTYPE -T /)" = ext4
findmnt -rno SOURCE,FSTYPE,OPTIONS -T /
marker=/root/rattle-persistence
if [[ $phase == normal ]]; then
    echo "$token" > "$marker"
    sync
    fio --name=storage --filename=/var/tmp/rattle-fio --size=64m --bs=64k \
        --rw=write --direct=1 --verify=crc32c --do_verify=1 --end_fsync=1 --unlink=1
    stress-ng --cpu "$cpus" --verify --timeout 5s --metrics-brief
    python3 - "$mem" <<'PY'
import mmap
import sys
size = min(5, int(sys.argv[1]) // 2) << 30
with mmap.mmap(-1, size) as data:
    for at in range(0, size, 4096):
        data[at] = (at >> 12) % 251
    for at in range(0, size, 4096):
        if data[at] != (at >> 12) % 251:
            sys.exit(f"memory mismatch at {at}")
print(f"Verified one byte per page across {size >> 20} MiB")
PY
else
    test "$(cat "$marker")" = "$token"
    echo "Persistence verified"
    fwts --version | grep -F 'V26.07.00'
    if [[ $phase == strict ]]; then
        stock=0
        fwts --batch --force-clean --results-output=/root/stock.log >/root/stock.out 2>&1 || stock=$?
        grep '^Total:' /root/stock.log
        echo "Stock FWTS exit $stock"
    fi
    mkdir -m 700 /run/fwts-iasl
    cp /root/libfwtsiasl.so.1 /run/fwts-iasl/
    echo "$library  /run/fwts-iasl/libfwtsiasl.so.1" | sha256sum --check
    rc=0
    LD_LIBRARY_PATH=/run/fwts-iasl fwts --batch --force-clean --results-output=/root/rattle-fwts.log \
        >/root/rattle-fwts.out 2>&1 || rc=$?
    grep '^Total:' /root/rattle-fwts.log
    echo "FWTS exit $rc"
    # The host independently gates on this exit and the complete extracted report.
fi
