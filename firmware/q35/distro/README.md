# Fedora Server on QEMU Q35

From the repository root with the [Rattle compiler](../README.md#toolchain) built, run

```bash
./firmware/q35/distro/run.sh
```

This builds the BIOS, prepares a Fedora 44 Server installation if absent, then tests
the firmware with no disk and with two cold boots of a private disk copy.
The default VM has **32 GiB RAM, four vCPUs and a 16 GiB ext4 disk**.

| Command | Use |
|---|---|
| `./firmware/q35/distro/run.sh shell` | Persistent serial root console. Run `systemctl poweroff` to stop |
| `CPUS=8 RAM_GIB=32 ./firmware/q35/distro/run.sh shell` | One socket, eight cores |
| `./firmware/q35/distro/run.sh fwts-shell` | Serial console with the FWTS test kernel command line |
| `./firmware/q35/distro/run.sh test /path/to/empty-directory` | Build and test a fresh installation |

## Host and disk

* Use x86-64 Fedora 44, AVX2, KVM access, QEMU 10.2.2, GCC, GNU binutils,
  Python 3, util-linux and e2fsprogs. Allow at least 32 GiB of available host RAM
  to exercise the full guest. The runner accepts 2–8 CPUs and RAM sizes of
  4, 8, 16, 32, 64 or 128 GiB. The 32 GiB configuration was tested with four and eight CPUs.
* First creation uses DNF5, Fedora release and updates repositories, network access
  and `sudo -n` for the temporary install root and filesystem builder. The image
  uses the current Fedora 44 packages. Exact versions are in `packages.txt`.
  After creation, building the ROM and running the guest need neither sudo nor network.
* The default directory is `../rattle-q35-artifacts/distro/run` relative to the repo
  root. Keep `vmlinuz` and `root.ext4` together. The kernel comes from this same
  installation and needs built-in VirtIO PCI, block and ext4 drivers. The ROM reads
  it through fw_cfg on every boot. Installing another kernel inside the guest
  does not update the external copy.
* The console grants root on ttyS0 automatically. The guest has no NIC, shared
  filesystem or SSH server. Use it only as a private test VM. Changes in `shell`
  persist. The tests use a sparse copy, retain logs under `check.*` and discard
  the test disk after success. Each directory supports one running VM at a time.

## Firmware

[reset.S](../reset.S) starts at the CPU reset vector. The BIOS uses
[QEMU fw_cfg](https://www.qemu.org/docs/master/specs/fw_cfg.html), a version 2
[boot record](../linux/README.md#reset-to-userspace) with zero initramfs length
and the [Linux 64-bit entry protocol](https://docs.kernel.org/arch/x86/boot.html).
There is no intermediate BIOS, bootloader or QEMU `-kernel` shortcut.

| Component | Contract |
|---|---|
| [Chipset and PCI](platform.S) | Enable Q35 ECAM at `0xb0000000`, ICH9 PM I/O at `0x600`, SCI and IRQ routing. Enumerate bus 0 and assign endpoint BARs within `0xc0000000..0xf0000000` and I/O `0xc000..0x10000`. Rattle checks the inventory for the host, LPC and modern VirtIO block controller |
| Memory | Validate two RAM extents from E820, 2 GiB below the PCI hole and the remainder above 4 GiB. Reserve the EBDA, ECAM, chipset ranges, ACPI NVS and SMBIOS. The firmware touches low RAM only |
| SMP | Start APs through a trampoline at `0x60000`. Program matching MTRRs on all CPUs, wait for the APs and park them until Linux sends INIT/SIPI. Check the enabled MADT processor count against fw_cfg |
| [ACPI and SMBIOS](main.rt) | Apply the [QEMU table loader](https://github.com/qemu/qemu/blob/v10.2.2/hw/acpi/bios-linker-loader.c) relocations and checksums. Publish RSDP v2, RSDT, XSDT, FADT 6.6, MADT, DSDT, MCFG and SMBIOS 3. The Q35 RTC uses IRQ8. The guest uses kvm-clock with HPET, SMM, S3 and S4 disabled |
| Storage | Linux binds virtio-pci and virtio-blk, mounts `/dev/vda` read-write and starts systemd from the disk. Firmware supplies the kernel separately. The prototype supports a single root bus and no PCI bridges |

## Acceptance and evidence

1. A boot without the VirtIO disk must return `M` on debugcon and exit 65.
2. On the normal kernel command line, verify systemd, memory, CPU count, PCI IDs,
   ACPI and the mounted block device. Check 64 MiB with direct `fio` I/O and CRC32C,
   run `stress-ng` on every CPU and verify one byte per 4 KiB page over 5 GiB at
   the default size. Save a unique marker and request ACPI S5.
3. Reboot the same test disk, verify the marker and run the complete noninteractive
   [Firmware Test Suite](https://manpages.ubuntu.com/manpages/noble/man1/fwts.1.html)
   batch. Only FWTS boots add `iomem=relaxed` inside the isolated VM so the root
   test process can compare PCI ECAM via /dev/mem with sysfs. Normal boots and the
   host retain their normal access restrictions. No tests are filtered.
4. Require the guest and QEMU to exit zero, ACPI poweroff on both boots, a passing
   FWTS exit status and summary, positive results for the required firmware tests,
   and a clean read-only `e2fsck`. Check `normal/serial.log`, `fwts/serial.log`,
   `fwts/results.log`, `results.log` and `e2fsck.log` in the printed test directory.

## Results on 20 December 2026

Fedora Server 44, kernel `7.3.9-200.fc44.x86_64`, systemd 259.10, FWTS 26.07.00,
fio 3.40 and stress-ng 0.22.02. QEMU 10.2.2 with KVM and four vCPUs.

| Measurement | Result |
|---|---|
| ROM | 196,608 bytes, SHA-256 `2d635fc679c6aeaf555873c9323e7661208c68b3b30346bfb77e4969ba325708` |
| Kernel | SHA-256 `16ea6a64d8891da98b6448c11a2c3f617f95efe630c1b3c855334e27150f12a9` |
| FWTS batch | Exit 0, 391 passed, 0 failed, 0 warnings, 10 aborted, 477 skipped, 11 informational |
| Aborted checks | CPU frequency scaling (7), TPM event log (2), UEFI boot path (1). The VM exposes none of these interfaces |
| MADT, FADT, MTRR, MCFG, wakealarm | 50, 31, 4, 2 and 6 passes respectively |

This result covers the specified KVM platform. With a virtual HPET enabled, FWTS
26.07 reported an HPET resource parsing warning and exited 1. The default machine
omits that device. The guest uses a conventional serial root console and an
unproved Rattle build. The host, firmware inputs and guest kernel are trusted.
No secure boot, physical hardware, sleep/resume or interactive FWTS certification
is claimed.
