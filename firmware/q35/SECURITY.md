# Q35 security argument

| Label | Scope for each row or paragraph |
|---|---|
| Proved | A named theorem, conditional on its hypotheses and trusted base |
| Tested | Observed build, execution or source inspection |
| Assumed | Trust dependency, engineering judgement or proposed requirement |

**Tested · Current image.** A custom BIOS starts Fedora from a pinned disk
kernel. Its [build](linux/build.sh) uses `--unproved --baseline --firmware-q35`.
There is **no reset-to-Linux proof**. The kernel check rejected a one-byte
change. The guest still executes files from writable storage.

## One checked example

**Tested · Source.** The [ACPI parser](../../rattle/firmware/q35/ranges/src/lib.rt) uses
`within` for table and checksum bounds. From the repository root, reproduce its separate library proof with

```bash
(cd rattle && bazel build //firmware/q35/ranges:q35_ranges)
```

**Proved · Library.** For every x86-64 `usize` triple, the function terminates
and accepts exactly when the mathematical end fits. There is no input
precondition. Short-circuiting makes the subtraction safe. The sum in the
specification uses unbounded natural numbers.

```rust
#[total]
pub fn within(start: usize, length: usize, capacity: usize) -> bool
    ensures { (result ≡ true) ↔ (start + length ≤ capacity) }
{
    start <= capacity && length <= capacity - start
}
```

**Tested · Negative control.** Replacing the second check with
`length <= capacity` in a scratch copy left the return proof unsatisfied.
Offset 15 and length 2 overrun a 16-byte buffer. The firmware
build [checks the proof manifest](COVERAGE.md#replay) and links the library's
prebuilt object. The theorem and object come from separate Bazel actions.
Their correspondence still relies on the compiler and build system.

**Proved · Table output.** A successful [checksum repair](COVERAGE.md#checked-contracts)
leaves the selected bytes summing to zero modulo 256. Only the checksum
byte may change. Successful installation implies valid sums for both
RSDP lengths and the SMBIOS anchor.

**Assumed · Meaning.** A table with a valid sum can still contain a wrong
address or describe hardware incorrectly. The caller must also supply a
stable buffer at the address the OS will read.

**Proved · E820 output.** The [final map check](../../rattle/firmware/q35/memory/src/lib.rt)
reads the serialized Linux boot parameters. Acceptance implies that for
any two declared records i < j, the end of i is at most the start of j.
It also limits which addresses the OS may treat as usable RAM.

**Proved · ACPI output.** For the fixed [Q35 graph](COVERAGE.md), the
validator ties the two roots to the same typed, disjoint tables, follows
the FADT to the DSDT and FACS and compares MADT and MCFG against the
supplied startup mask and ECAM base. AML meaning remains outside the claim.

**Tested · Observations.** The BSP records ID 0. Each AP reports its
CPUID ID after cache setup. Assembly reads both PCIEXBAR words. The
adapter checks the enable bit and supplies the observations to Rattle.

**Assumed · Memory ownership.** The RAM size and Q35 device layout must
match reality. The result holds for the bytes at validation. Keeping
those bytes stable until Linux reads them still requires trusted code
and cooperative DMA devices.

**Proved · Disk completions.** The [mailbox contract](../../rattle/firmware/q35/policy/src/lib.rt)
requires a successful noninitial request to have the expected three
descriptors, LBA, destination, length, head ID and success status.

**Tested · Faults.** [QEMU fixtures](distro/README.md#fail-stop-tests)
exercise short transfers, changed links and misleading kernel headers.
**Assumed** · DMA cannot alter memory outside the buffers or race their
use. Checking a completion cannot undo an earlier device write.

**Proved · Kernel comparison.** [The digest theorem](SHA256.md) relates
the entire bounded kernel slice to a functional SHA-256 specification.
**Assumed** · The specification matches NIST, the pin comes from a trusted
source and DMA cannot change the measured bytes before execution.

## Mechanism and limits

| Status | Guarantee and scope |
|---|---|
| Tested | The [compiler](../../rattle/docs/GUIDE.md#proofs) translates source to an intermediate representation (MIR). Types, borrowing, operations and contracts generate obligations. Tactics construct proof terms for AnTT to check. The range build produced `q35_ranges.theorem` using cached dependencies |
| Proved | For verified MIR, [IsVerified](../../rattle/logic/guarantees/README.md) excludes undefined behavior such as out-of-bounds memory access and use after free, including in checked unsafe code. A claim must separately exclude explicit panic |
| Proved | [Ordinary arithmetic and indexing](../../rattle/docs/GUIDE.md#operators-need-proofs) require bounds proofs. Explicit wrapping is legal. Termination needs a totality argument |
| Proved | Upstream [IsBuiltFrom](../../rattle/compiler/backend/codegen/specs/Program.antt) and [IsCompiledFrom](../../rattle/compiler/backend/refinement/linux/specs/Executable.antt) carry verified, closed, foreign-free programs to a modeled Linux process. They allow resource aborts, including stack exhaustion at any call. No time bound follows |
| Tested | [Q35 startup](../../rattle/compiler/backend/runtime/src/thread.rt) uses a private stack and returns to assembly. The CLI rejects a firmware verdict. Indexing and arithmetic lack automatic runtime guards, so skipping proofs can allow memory corruption. The Linux backend proof has not been independently replayed here. The [model boot demo](../../x86-model/x86-run/docs/BOOT.md) preloads the kernel and page tables on another board |
| Assumed | Rejecting malformed input needs a correct format specification and coverage of all callers. A range proof alone cannot establish that the address belongs to RAM, that a table is honest or that two ranges are disjoint |
| Assumed | TOCTOU requires immutable snapshots or exclusive ownership through use, including DMA and other CPUs. SMM call-out prevention requires explicit control-flow and memory isolation. Q35 runs with SMM off |
| Assumed | Bad specifications, silicon behavior, side channels, physical attacks, compromised dependencies and signing infrastructure need independent controls. No evidence here excludes them |

**Tested · Protection.** [Permissions and fault tests](BOUNDARIES.md) cover
the paged firmware phase. At Linux handoff the decompressor can write and
execute its workspace. Firmware W^X does not cover that interval.

## Trusted computing base

| Status | Component | Required trust |
|---|---|---|
| Assumed | Proofs | Contracts, MIR semantics, AnTT kernel, elaborator, caches and interfaces. Review the [known holes](../../rattle/docs/THREAT_MODEL.md) and [soundness record](../../antt/docs/soundness-record.md) |
| Assumed | Build | Source lowering, patched compiler executable, bootstrap, linked AnTT and musl, driver, Bazel and caches, assembler, linker, packer and pin provisioning. The executable itself has no verification verdict |
| Assumed | Runtime | Q35 startup, pointer fixups, stack reserve, type tables, generated code, panic and overflow handlers. Reusing upstream routines does not transfer their Linux startup assumptions |
| Assumed | Assembly | Reset, GDT, paging, AP startup, PCI, MMIO, fw_cfg, VirtIO MMIO and DMA, device reset, interrupt state and Linux jump |
| Assumed | Hand-written unsafe code | Physical slices and copies in [platform code](distro/main.rt) and [Linux preparation](linux/main.rt) require valid, nonaliasing, stable mappings. [Library contracts](COVERAGE.md) leave physical provenance and full boot protocol interpretation open |
| Assumed | Platform and OS | Trusted host, KVM, Q35 layout, CPU features, QEMU tables and cooperative DMA devices. ROM integrity, expected digest, kernel, root filesystem and modules remain trusted. No verified update or rollback policy |
| Assumed | Stage A additions | openSIL C and its glue, PSP/ABL handoff, applicable AGESA or vendor binaries, microcode, board configuration and hardware. A narrow interface limits dependencies. Foreign contracts are assumptions. Privileged C may already have changed memory or registers before returning |

## Comparison

**Assumed · Engineering judgement.** These comparisons concern default development
models. Individual deployments can add proofs, verified boot and other controls.

| Status | Baseline | Relative position |
|---|---|---|
| Assumed | [coreboot in C](https://doc.coreboot.org/lib/ramstage_bootstates.html) | The checked helper has a universal arithmetic contract beyond normal C type checking. Both stacks rely on early assembly and silicon behavior. Coreboot has broader board support, field review and recovery tooling |
| Assumed | coreboot with a [Rust payload](https://doc.rust-lang.org/book/ch20-01-unsafe-rust.html) | Safe Rust protects the payload under its unsafe contracts. Earlier C remains outside that scope. Rattle can check functional contracts and unsafe code, but this unproved ROM lacks the safety evidence of a reviewed safe Rust payload |
| Assumed | [EDK II](https://tianocore-docs.github.io/EDK_II_Secure_Coding_Guide/draft/) | Rattle can turn review rules into checked obligations. EDK II has mature UEFI integration, security guidance and deployment tooling. This ROM has no equivalent update, SMM or key-management evidence |

## Public claim

**Tested · Defensible today.** QEMU Q35 boot, negative tests and one separately
checked range contract. [Measurements and limitations](distro/README.md).

**Assumed · Evidence needed.** A comparative security claim needs a fixed
board, adversary, configurations, competing versions and measurable properties.
Publish proof coverage through the actual ROM bytes, remaining privileged code
and assumptions, independent proof replay and audit, signed reproducible builds,
rollback and recovery tests, adversarial device tests and hardware results.
Without comparable measurements, “most secure firmware” is unsupported.

**Assumed · Next steps.** [Proof order and acceptance criteria](PROOF_PLAN.md).
