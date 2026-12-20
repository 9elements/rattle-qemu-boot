# Rattle on QEMU Q35

[Coverage](COVERAGE.md) · [Security argument](SECURITY.md) · [Proof priorities](PROOF_PLAN.md) · [Hardware plan](HARDWARE.md)

For a 32 GiB Fedora Server guest with SMP, PCI, ACPI, VirtIO disk boot and networking,
see [distribution boot and FWTS](distro/README.md).

For the 256 MiB BusyBox shell, run `./firmware/q35/linux/run.sh shell`.
See [Linux boot](linux/README.md) for the automated test, dependencies and handoff.

## First boot

From the repository root, with the patched compiler in `rattle/build/rattle`:

```bash
./firmware/q35/test.sh
```

The script rebuilds the control and both stages from source, packs the ROMs and boots each
with QEMU TCG. The optional first argument sets the output directory (default
`../rattle-q35-artifacts/run`). Each build keeps its command, input and compiler hashes,
ELF, segment and relocation listing, disassembly, ROM, instruction trace, raw debugcon
output, stderr and host exit status. `RATTLE` can select an absolute compiler path.

## Toolchain

Use x86-64 Linux with AVX2, Bash, GNU coreutils, GCC, binutils, Python 3 and
`qemu-system-x86_64`. A fresh compiler build also needs Git, Make, rustup, Cargo and
network access. For Bazel tests, install Bazelisk as `bazel`. From the repository root:

```bash
export GOBIN="$(realpath ..)/rattle-q35-artifacts/bin"
mkdir -p "$GOBIN"
go install github.com/bazelbuild/bazelisk@v1.27.0
ln -sfn bazelisk "$GOBIN/bazel"
export PATH="$GOBIN:$PATH"
(cd antt && rustup target add x86_64-unknown-linux-musl)
(cd rattle && ./bootstrap.sh)
```

For a rebuild from a compatible existing compiler, use `(cd rattle && ./bootstrap.sh build/rattle)`.
Both bootstrap commands replace the stage directories. Save a known-good compiler outside them.

## Checks

| Command from the repository root | Coverage |
|---|---|
| `./firmware/q35/test.sh` | Exact bytes and statuses, identical loader, one-byte change in generated code, wrong expectation, oversized PT_LOAD, kernel overlap, panic, overflow and ten rejected option sets |
| `./firmware/q35/linux/run.sh` | Handoff probe, malformed inputs and serial Linux shell |
| `./firmware/q35/loader.sh ../rattle-q35-artifacts/control-only` | Assembly control without Rattle |
| `./firmware/q35/linux.sh ../rattle-q35-artifacts/linux` | Exact `hello\n` from Bazel cat and uncached stack test |
| `(cd rattle && bazel test --nocache_test_results //compiler/backend/runtime:runtime_test //compiler/backend/codegen:codegen_test //compiler/cli:cli_test)` | Compiler crate checks |

## Results on 19 December 2026

Upstream `3237c1496bb7566637d2bacf51c67d8c984d4e56`, branch `qemu-first-boot`.
Fedora 44, QEMU 10.2.2, GCC 16.2.1, binutils 2.46.1, Python 3.14.10, Bash 5.3.9,
Make 4.4.1, Bazelisk 1.27.0, Bazel 9.3.1, Rust nightly 2026-08-15
(`rustc 1.99.0-nightly d453bdd8f`, `cargo 1.99.0-nightly eb98b54bc`).

| ROM (65,536 bytes each) | Debugcon hex | Exit | SHA-256 |
|---|---|---:|---|
| control | `41` | 33 | `5a18347110c2385cb76cf9bf76ed77689d78bf0c48df6504eea4658ade1ff229` |
| rattle-R | `52` | 33 | `e0bda3c2f0541706f5a4f186ad771ba5d0d71f3d644b8744fea84e79503cc6ef` |
| rattle-T | `54` | 33 | `2412078ea50bbc7089e2830323ed1cf9db74426ebdb6a51f70642e4db9e209f7` |
| overflow | empty | 35 | `da0347c3cd3c3ac5bed0bdc488900a53ddc509c0ae9939b97312fb7897005795` |
| panic | empty | 37 | `e9c720ac5f1b8c71eed62d3241bdbe9cfa79c4ecf24275d1f5bf7dc625f9a99e` |

| Compiler | SHA-256 | Linux cat | Stack |
|---|---|---|---|
| Upstream | `f33002fbf311d44a0c1d4df229dbcbed5bdb06e401a992fb12f615fdc35747e0` | `hello\n` | pass |
| Patched | `3e3a69bbdf46d3362aaa212a05a105ab92ca243cd0170ed36722a8287bc3d960` | `hello\n` | pass |

## Reset and entry contract

* One Q35 CPU, `-cpu max`, 256 MiB. The [QEMU BIOS loader](https://github.com/qemu/qemu/blob/v10.2.2/hw/i386/x86-common.c#L949-L1007)
  maps the ROM at the top of 32-bit physical memory. The reset vector at `0xfffffff0`
  jumps to `0xfffff040`. Interrupts stay masked. The stub tests A20, enters protected
  mode, identity maps 4 GiB with six pages at `0x1000..0x7000`, then enables long mode.
  XCR0 enables x87, SSE and AVX. QEMU exposes AVX2 and BMI1 for the linked helpers.
* The final 4 KiB contains a 64-byte manifest area and the loader. The little-endian
  manifest holds the 32-bit entry address and three records of four 32-bit words each
  (ROM source, RAM destination, file size, memory size). The loader copies each segment
  and clears its remaining bytes. The trusted static PIE uses a 2 MiB load bias.
  The R/T stages span `[0x200000, 0x310000)`, including 1 MiB for type tables.
* The loader calls `_start` with RSP initially `0x200000`. The return address and
  alignment pad occupy 16 bytes. R12 holds the configured stack size, R13 its low
  address and R15 that address plus the 4,112-byte reserve. RBP and R14 start at zero.
  The wrapper records settings, applies the single relative pointer fixup once, initializes
  requested static tables and calls `probe::main` with a 16-byte aligned stack.
  The loader consumes only AL. All other registers may be clobbered.
* The traces show `0x2030c9` calling `0x203010`. At `0x20302a` the generated
  instruction loads `0x52` or `0x54`. Two returns lead to `out 0xe9, al` at
  `0xfffff1d2`. Only the immediate and the eight-byte ELF build ID differ in the ROMs.
  [QEMU debug-exit](https://github.com/qemu/qemu/blob/v10.2.2/hw/misc/debugexit.c#L30-L35)
  converts the write of 16 at port `0xf4` to status 33.

## Scope

Experimental `build --unproved --baseline --firmware-q35` only. The loader trusts the
host packer and compiler. Its mappings lack memory protection, and the IDT handles only
breakpoints and invalid instructions. An unrelated invalid instruction would also exit 37.
The first-boot images use no OS, heap, threads or device discovery. The Linux theorem does not cover this boot.
