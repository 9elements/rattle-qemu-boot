# Linux from a Rattle BIOS

From the repository root with the [Q35 compiler](../README.md#toolchain) built, run

```bash
./firmware/q35/linux/run.sh
```

This builds the ROM, tests the handoff and boots Debian Linux to an interactive
BusyBox shell over COM1. The test sends commands, verifies the replies and reboots.
For a manual session, use `./firmware/q35/linux/run.sh shell`. Type `exit` to reboot.
QEMU exits on reset. The guest runs as root with a volatile initramfs and no network or disk.

## Inputs and outputs

* Additional host tools are curl, GNU tar and xz. The first run downloads about 34 MiB
  of Debian packages. [packages.sh](packages.sh) checks SHA-256 on every run, then
  extracts the kernel and static BusyBox without installing them. Building the
  deterministic newc archive requires no root privileges.
* `run.sh [test|shell] [output-directory]` defaults to `../rattle-q35-artifacts/linux/run`
  relative to the repository root. Keep the two cached `.deb` files in its `packages/`
  directory for offline builds. Use a separate directory for each concurrent run.
* `KERNEL=/path/to/bzImage ./firmware/q35/linux/run.sh test /tmp/rattle-linux`
  selects an existing kernel. It needs built-in initramfs, devtmpfs, procfs,
  sysfs, ELF and script support, the 8250 console and legacy PIC/PIT support.
  `RATTLE` selects an absolute compiler path.
* `build.log` records the revision, tool versions, compiler, sources and hashes.
  Inspect `boot.elf`, `boot.readelf`, `boot.dis`, `loader.elf`, `enter_linux.dis`,
  `probe/trace`, `results.log` and `guest/serial.log`. Each test directory keeps the
  QEMU command, configuration, debugcon bytes, stderr and status. Replay its command
  from the output directory.

## Reset to userspace

1. QEMU Q35, TCG, one `max` CPU, 256 MiB, `-bios boot.rom`. The [reset stub](../reset.S)
   enters long mode and loads a static PIE. The guest uses no SeaBIOS, UEFI,
   `-kernel`, `-initrd` or `-append`.
2. [fw_cfg.S](fw_cfg.S) reads the [QEMU directory](https://www.qemu.org/docs/master/specs/fw_cfg.html)
   (at most 256 records) and checks each file size before DMA. `opt/rattle/boot`
   contains a little-endian `<4sHHIIQ` record with magic `RTQ1`, version 1,
   command length, kernel length, initramfs length and RAM size in bytes.
   Printable ASCII command bytes follow, without a terminator. The other files
   are `etc/e820`, `opt/rattle/kernel` and `opt/rattle/initrd`.
3. [main.rt](main.rt) checks the lengths and the [Q35 memory map](https://github.com/qemu/qemu/blob/v10.2.2/hw/i386/pc.c).
   It requires a single contiguous low RAM extent and allows high reserved ranges.
   It reserves the PC hole at `0x9f000..0x100000`, builds the zero page, terminates
   the command line and copies the protected-mode image. The loader accepts
   relocatable 64-bit bzImages with protocol 2.12+, preferred address 16 MiB
   and initialization footprint at most 112 MiB.
   A [second check](../../../rattle/firmware/q35/memory/src/lib.rt) decodes
   the finished E820 page. A rejected map returns `E` before the payload copy.
4. Only a return of `L` enables the [Linux 64-bit entry](https://docs.kernel.org/arch/x86/boot.html).
   The adapter routes legacy PIC interrupts through local APIC LINT0, sets CS to
   `0x10`, DS/ES/SS to `0x18` and RSI to `0x90000`. It transfers control at
   `0x01000200` with interrupts masked and the first 4 GiB identity mapped.
5. The kernel unpacks the initramfs. [PID 1](init) mounts devtmpfs, procfs and
   sysfs, then starts the shell on ttyS0. The test checks the kernel release against
   the boot log, x86-64 architecture, PID 1, exact command line, file write/read,
   timer and serial IRQ counts, reboot message and host exit status.

| Physical address | Purpose |
|---|---|
| `0x1000..0x8000`, `0x12000..0x14000` | Page tables |
| `0x14000..0x1c000`, `0x8048` | Page-table snapshot, Linux execution page count |
| `0x8000`, `0x8010`, `0x9000` | DMA descriptor, lengths and RAM size, directory |
| `0x10000`, `0x11000` | E820 (2,560 bytes max), boot record (4 KiB max) |
| `0x20000`, `0x90000` | Command line (2,047 bytes plus NUL), 4 KiB boot parameters |
| 1–2 MiB, 2–16 MiB | Stack, Rattle stage including 1 MiB for type tables |
| 16–128 MiB | Kernel workspace |
| 128–192 MiB, 192–240 MiB | Source bzImage, initramfs |

## Results on 20 December 2026

QEMU 10.2.2, Fedora 44, [first-boot toolchain](../README.md#results-on-20-december-2026).
The 131,072-byte BIOS is common to all tests except the two explicit NX mutations.

| Case | Debugcon hex | Host exit |
|---|---|---:|
| [Probe](payload.S) checking registers, flags, E820, command and initramfs | `4c 50` | 33 |
| Short record, truncated command or embedded NUL | `43` | 65 |
| Record larger than 4 KiB | `46` | 67 |
| Writable stage or RAM leaf with NX cleared (two test ROMs) | `56` | 65 |
| Split RAM | `4d` | 65 |
| Truncated bzImage header | `48` | 65 |
| Kernel workspace overlap | `53` | 65 |
| Debian `6.12.117+deb13-cloud-amd64` | `4c` | 0 |

| Artifact | SHA-256 |
|---|---|
| BIOS | `26265b483644872d4e97f20f23175178027177d305a16620de5b7bc2a648fe55` |
| Debian bzImage | `ed8f0dbdbefe3994093937f5ee934818ae902b88cb0b6bc423811c10d55b87b0` |
| BusyBox initramfs | `ba0cf63b77a4076b420caaf36beea0e47ce2cd57d4c29038185eb0c4653aeda6` |

The probe trace shows a call to generated `boot::main` at `0x20f120`, the AL
write at `0xffffe2e2`, the far return at `0xffffe8e9` and probe entry at `0x1000200`.

QEMU experiment only. The firmware trusts the host, compiler, kernel and initramfs.
The guest does no signature verification. See [checked contracts](../COVERAGE.md) and [mapping assumptions](../BOUNDARIES.md). ACPI,
PCI discovery, SMP, storage and physical hardware are outside this test.
