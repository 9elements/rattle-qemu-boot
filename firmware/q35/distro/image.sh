#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
# Build on Fedora without mounting the guest filesystem or exposing a host drive.
set -euo pipefail

src=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$1"
out=$(realpath "$1")
if [[ -e $out/root.ext4 || -e $out/vmlinuz ]]; then
    echo "Choose a new directory to create a fresh disk and kernel." >&2
    exit 1
fi
tmp=$(sudo -n mktemp -d /var/tmp/rattle-f44.XXXXXXXX)
trap 'sudo -n rm -rf --one-file-system -- "$tmp"' EXIT
root=$tmp/root
sudo -n mkdir "$root"
sudo -n dnf --use-host-config --installroot="$root" --releasever=44 --repo=fedora --repo=updates \
    --setopt=install_weak_deps=False -y install \
    fedora-release-server fedora-release-identity-server systemd systemd-udev \
    dbus-broker dbus-tools systemd-resolved hostname passwd util-linux \
    bash coreutils grep sed gawk findutils less which procps-ng kmod kbd \
    iproute iputils pciutils usbutils dmidecode acpica-tools fwts e2fsprogs \
    kernel-core kernel-modules-core kernel-modules dracut dnf5 python3 \
    openssh-clients stress-ng fio time tar gzip zstd nano bash-completion sysstat openssl psmisc
kernel=$(sudo -n chroot "$root" rpm -q kernel-core --qf '%{VERSION}-%{RELEASE}.%{ARCH}')
modules="$root/usr/lib/modules/$kernel"
for driver in VIRTIO_BLK VIRTIO_PCI EXT4_FS DEVTMPFS_MOUNT ACPI SMP SERIAL_8250_CONSOLE; do
    sudo -n grep -qx "CONFIG_$driver=y" "$modules/config" || {
        echo "Kernel $kernel needs CONFIG_$driver=y for direct root boot" >&2
        exit 1
    }
done
sudo -n test -x "$root/usr/bin/fwts"
sudo -n test -x "$root/usr/lib/systemd/systemd"
sudo -n install -m 0644 "$src/console.service" "$root/etc/systemd/system/rattle-console.service"
sudo -n systemctl --root="$root" mask serial-getty@ttyS0.service
sudo -n systemctl --root="$root" enable rattle-console.service
sudo -n systemctl --root="$root" set-default multi-user.target
sudo -n rm -f "$root/etc/resolv.conf"
echo "nameserver 10.0.2.3" | sudo -n tee "$root/etc/resolv.conf"
echo 'rattle' | sudo -n tee "$root/etc/hostname"
echo '/dev/vda / ext4 defaults 0 1' | sudo -n tee "$root/etc/fstab"
sudo -n truncate -s 0 "$root/etc/machine-id"
sudo -n chroot "$root" rpm -qa | sort > "$out/packages.txt"
sudo -n install -m 0644 "$modules/vmlinuz" "$root/boot/vmlinuz"
sudo -n truncate -s 16G "$tmp/root.ext4"
sudo -n mkfs.ext4 -b 4096 -L rattle -d "$root" "$tmp/root.ext4"
sudo -n chown "$(id -u):$(id -g)" "$tmp/root.ext4"
sudo -n chmod 0711 "$tmp"
cp --sparse=always --reflink=auto --no-clobber "$tmp/root.ext4" "$out/root.ext4"
sudo -n cat "$modules/vmlinuz" | tee "$out/vmlinuz" > /dev/null
echo "Fedora kernel $kernel"
sha256sum "$out/vmlinuz"
python3 "$src/pin.py" "$out"
