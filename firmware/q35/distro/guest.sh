#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
# Executed over the guest serial console.
set -euo pipefail
phase=$1 cpus=$2 mem=$3 token=$4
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
for table in FACP APIC DSDT MCFG; do
    test -s "/sys/firmware/acpi/tables/$table"
done
lspci -nn
test "$(cat /sys/bus/pci/devices/0000:00:01.0/device)" = 0x1042
test "$(findmnt -rno MAJ:MIN -T /)" = "$(cat /sys/block/vda/dev)"
test "$(findmnt -rno FSTYPE -T /)" = ext4
findmnt -rno SOURCE,FSTYPE,OPTIONS -T /
marker=/root/rattle-persistence
if [[ $phase == normal ]]; then
    if grep -q 'iomem=relaxed' /proc/cmdline; then exit 1; fi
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
    fwts --version
    rc=0
    fwts --batch --force-clean --results-output=/root/rattle-fwts.log >/root/rattle-fwts.out 2>&1 || rc=$?
    grep '^Total:' /root/rattle-fwts.log
    echo "FWTS exit $rc"
    exit "$rc"
fi
