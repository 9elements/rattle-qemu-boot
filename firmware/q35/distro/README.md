# Fedora Server on QEMU Q35

From the repository root with the [Rattle compiler](../README.md#toolchain) built, run

```bash
./firmware/q35/distro/run.sh diagnose
```

This tests the normal ROM with the stock Linux memory policy, then boots a
separate diagnostic ROM with relaxed guest MMIO checks. The final status is
the diagnostic result. A strict FWTS failure is printed and recorded separately.
Only the exact MCFG denial below permits continuing to the diagnostic boot.

| Command | Use |
|---|---|
| `./firmware/q35/distro/run.sh test` | Normal boot and strict FWTS. Returns the strict FWTS exit status, currently **1** on Fedora 44 |
| `./firmware/q35/distro/run.sh shell` | Persistent serial root console with isolated networking. Run `systemctl poweroff` to stop |
| `NETWORK=nat ./firmware/q35/distro/run.sh shell` | Opt into user-mode outbound networking, no forwarded host ports |
| `CPUS=8 RAM_GIB=32 ./firmware/q35/distro/run.sh shell` | One socket, eight cores |
| `./firmware/q35/distro/run.sh diagnose /path/to/empty-directory` | Fresh installation and both FWTS profiles |

## Build and storage

* Use x86-64 Fedora 44 with AVX2, KVM, QEMU 10.2.2, GCC, GNU binutils,
  Python 3.11+, Bazelisk as `bazel`, util-linux and e2fsprogs. Default guest size is 32 GiB with four
  vCPUs. Allow sufficient free host memory for the guest workload.
* First creation needs DNF5, Fedora 44 release and updates repositories and
  `sudo -n` for the temporary install root. The command creates a 16 GiB sparse
  ext4 disk in `../rattle-q35-artifacts/disk/run`. Exact RPMs are in `packages.txt`.
  The guest needs built-in VirtIO PCI, block and ext4 drivers. The NIC uses
  the distribution's virtio_net module.
* Test preparation builds the FWTS decoder once as an ordinary user. Install
  Git, make, autoconf, automake, libtool, flex, bison, m4, pkgconf-pkg-config
  and glib2-devel. GitHub access is needed for the pinned FWTS source.
  Subsequent boots use the cache. Interactive boots need no decoder.
* [Provisioning](pin.py) records the first sector, exact byte count and SHA-256
  of the trusted kernel in a 44-byte `kernel.pin`. It checks that `/boot/vmlinuz`
  is contiguous and that reading those disk blocks matches the reference from
  the kernel RPM. Keep the pin with the trusted build inputs. Boot and ROM
  rebuilds require no external vmlinuz. New or moved kernels require explicit
  reprovisioning from a trusted image. Build a new directory and retain the old
  ROM and disk as a pair for rollback.
* The console grants root on ttyS0. Only use trusted host and guest inputs.
  Interactive changes persist. Tests use a private copy and place results in
  `check.*`. Avoid running multiple VMs against one directory.

## Reset to userspace

[Checked Rattle](../../../rattle/firmware/q35/io/src/lib.rt) computes BAR
allocations and builds each VirtIO read. The loader reloads the stage for
every call. Assembly passes a 28-byte mailbox at `0x8050`. Request mode 1
uses capacity at +4, ordinal at +12, completed ID at +16, used length at +20
and status at +24. The 44-byte kernel pin is at `0x8080`. Modes 2 and 3
take a memory or I/O mask and cursor at +4 and +8 and return base and end
at +12 and +16. Mode 0 selects the final digest check and boot.


[reset.S](../reset.S) enters long mode and starts the Q35 loader from the custom
BIOS. QEMU supplies platform metadata through [fw_cfg](https://www.qemu.org/docs/master/specs/fw_cfg.html).
The ROM owns the command line. The QEMU command has no `-kernel`, `-initrd` or
custom `-fw_cfg` argument.

| Component | Contract |
|---|---|
| [PCI](platform.S) | Enable ECAM at `0xb0000000`, compare the first 16 host-bridge configuration bytes with CF8/CFC, enumerate bus 0 and assign BARs. Require Q35, ICH9, VirtIO block at 00:01.0 and Ethernet at 00:02.0. No downstream bridges |
| [Disk](block.S) | Require QEMU's modern [VirtIO PCI layout](https://docs.oasis-open.org/virtio/virtio/v1.2/virtio-v1.2.html), negotiate VERSION_1, check capacity, poll one split-ring read at a time with finite waits, check completion length and status, reset the device and disable bus mastering |
| [Kernel](main.rt) | Bound staging to 64 MiB from 128 MiB. Check the [SHA-256](../SHA256.md) of the exact file bytes against the ROM pin before [bzImage validation and handoff](../linux/main.rt). Linux mounts `/dev/vda` read-write without an initramfs |
| Memory | Two validated RAM extents, 2 GiB below the PCI hole and the remainder above 4 GiB. Reserve EBDA, ECAM, chipset ranges, ACPI NVS and SMBIOS. [Recheck the serialized E820 map](../../../rattle/firmware/q35/memory/src/lib.rt) before copying the kernel |
| SMP | Start APs at `0x60000`, program matching MTRRs and park APs until Linux INIT/SIPI. Check each enabled MADT ID against the actual startup bitmap and fw_cfg count |
| ACPI | Link QEMU's tables, require an HPET at `0xfed00000`, publish RSDP v2, RSDT, XSDT, FADT 6.6, MADT, DSDT, MCFG and SMBIOS 3. SMM, S3 and S4 disabled. Linux may select kvm-clock with HPET present |
| Network | VirtIO Ethernet, `10.0.2.15/24`, gateway `10.0.2.2`, DNS `10.0.2.3`. QEMU user-mode networking with `restrict=on` for all tests. The test guest pings the gateway and reads a new challenge from QEMU's built-in TFTP server |

## Fail-stop tests

[QEMU fixtures](boundaries.py) first reproduce the normal ROM byte for byte.
Each fixture uses the same boot ELF and a private sparse disk with the real
kernel extent. Required outcomes are a single debug byte, exit 65, no serial
output and no Linux handoff. A timeout, reset or additional byte fails.
The [result handler](../reset.S) emits AL before testing for L (0x4c).
Only L branches to `enter_linux`. On `8f7e610f4` the self-loop case
reached L. With descriptor readback it stops at D. All 16 cases passed
twice on the four-CPU profile.

| Fault | Count | Byte |
|---|---:|---|
| First or last transfer short, status byte missing from used length, excess length | 4 | D |
| Wrong used head or error status | 2 | D |
| Self-loop, back-edge, NEXT on tail, changed LBA or changed span | 5 | D |
| Damaged header with the original pin | 1 | K |
| Bad magic with a fixture pin | 1 | H |
| Inflated syssize, undersized init_size or a short setup header with fixture pins | 3 | S |

The first eleven cases use a test-only loader to change the DMA-visible
response after a real completion fence and before the service reads it.
The driver owns the descriptors. Loop tests simulate corruption of driver
memory. They do not model QEMU returning a chain. A reported short transfer
tests length handling. The existing short-disk case exercises real capacity
rejection. A device can still lie about DMA or corrupt unrelated memory.

For the last four cases only the pin in the test ROM changes so the parser
sees authenticated malformed bytes. The harness verifies that difference.
The original disk and release loader stay unchanged. Logs, injected assembly,
fixture ROMs and exit bytes are under `check.*/boundaries/`. Replay on the
existing build with a new output directory from the repository root.

```bash
python3 firmware/q35/distro/boundaries.py ../rattle-q35-artifacts/disk/run ../rattle-q35-artifacts/disk/faults
```

## Firmware Test Suite

Each test first checks the hash implementation against Python hashlib, then
expects missing storage, one changed kernel byte and a short disk to exit 65
with debug bytes `M`, `K` and `D`. The normal boot checks systemd, PCI, SMP, RAM,
networking, 64 MiB of direct fio I/O with CRC32C, five seconds of stress-ng
and one byte per 4 KiB page over 5 GiB. Cold boots check a unique persistent
file. Every successful boot must power off via ACPI S5. The host checks ext4
with read-only e2fsck.

**Table profile.** The [checked graph](../COVERAGE.md) accepts the QEMU
10.2.2 five-entry roots with a variable-length DSDT, 2–8 consecutive
xAPIC IDs and PCIEXBAR readback 0xb0000001. Unsupported layouts stop with
M before handoff. Additional 2- and 8-CPU, 4 GiB probes reached Linux MCFG
discovery. The full tests below use four CPUs.

**HPET.** FWTS 26.07.00's bundled ACPICA [byte-list parser](https://github.com/fwts/fwts/blob/V26.07.00/src/acpica/source/components/parser/psargs.c)
leaves the actual length unset. Its [resource disassembler](https://github.com/fwts/fwts/blob/V26.07.00/src/acpica/source/components/disassembler/dmresrc.c)
then rejects the resource template. Standalone iASL correctly disassembles
the same AML. The [parser patch](fwts-iasl.patch) bounds the package against
the end of the AML and records the measured byte count. The existing length
checks and all FWTS tests remain intact. [decoder.sh](decoder.sh) builds only
libfwtsiasl from commit `b7c224c5c9950a7080a8023e8fb45abde2fdaa54`. The guest
verifies the library hash and selects it for a single process. This local fix
has no upstream approval. The persistent guest keeps the original packages.

**MCFG.** The [FWTS comparison](https://github.com/fwts/fwts/blob/V26.07.00/src/acpi/mcfg/mcfg.c)
requires a direct /dev/mem mapping. Linux [marks ECAM busy](https://github.com/torvalds/linux/blob/v7.3/arch/x86/pci/mmconfig-shared.c)
and Fedora enables [CONFIG_IO_STRICT_DEVMEM](https://github.com/torvalds/linux/blob/v7.3/kernel/resource.c).
The map is reserved, the PCI config paths agree in firmware and Linux enumerates
the devices. Firmware cannot grant this userspace mapping under the guest kernel
policy. The optional diagnostic ROM adds `iomem=relaxed` only to its own guest.
The default ROM has no such command-line option.

All reports come from `fwts --batch --force-clean` without test filters. See
`strict/stock.log`, `strict/results.log`, `diagnostic/results.log`, each
`serial.log`, `fwts.status` and `e2fsck.log` in the printed test directory.
The stock report preserves the distribution decoder warning.

## Results on 20 December 2026

Fedora Server 44, kernel `7.3.9-200.fc44.x86_64`, systemd 259.10, FWTS 26.07.00,
QEMU 10.2.2 KVM on AMD, 32 GiB with 4 vCPUs. The pre-gate ROM also reached
systemd with 8 online vCPUs. Both used the isolated NIC. The disk was provisioned
from a copy of the previous Fedora installation with the new service and DNS
settings. Fresh DNF installation and external NAT traffic remain untested.

| Artifact | SHA-256 |
|---|---|
| Normal BIOS, 196608 bytes | `89348974e21bc17c94bc6f6c321d7af28cd004789f9cdc891acb63010e9b2171` |
| Diagnostic BIOS, 196608 bytes | `2ae219e80f2141c898a7a9532180f4bc720fcb95a01cfcdf3fed6c90b5ac2fc2` |
| Kernel, 19286376 bytes from LBA 165504 | `16ea6a64d8891da98b6448c11a2c3f617f95efe630c1b3c855334e27150f12a9` |

The kernel pin protects the selected file under a trusted ROM, host and DMA
model. It does not authenticate the root filesystem, modules, userspace,
firmware updates or rollback state. See the [checked range predicate and proof limits](../SECURITY.md).

| Unfiltered batch | Pass | Fail | Abort | Warn | Skip | Info | Exit |
|---|---:|---:|---:|---:|---:|---:|---:|
| Strict, Fedora RPM | 378 | 1 | 10 | 1 | 480 | 11 | 1 |
| Strict, corrected decoder | 379 | 1 | 10 | 0 | 480 | 11 | 1 |
| Diagnostic, corrected decoder | 380 | 0 | 10 | 0 | 480 | 11 | 0 |

All ten aborts concern absent CPU frequency scaling, TPM and UEFI interfaces.
The corrected decoder passed all five HPET checks under both policies.
