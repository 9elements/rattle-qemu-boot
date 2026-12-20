# Q35 proof priorities

**Assumed · Target property.** For the specified machine and immutable ROM,
every execution either stops without entering the OS or transfers control
to the exact authorized kernel bytes with the specified memory ownership,
processor state and platform tables. Progress on valid inputs is a separate
obligation. This property alone does not authenticate userspace.

**Proved · Current scope.** The [library contracts](COVERAGE.md) cover
x86-64 MIR. The [range predicate](SECURITY.md#one-checked-example)
illustrates the mechanism.

**Tested · Link.** The [build gate](COVERAGE.md) requires current proof
artifacts before linking prebuilt library objects.

**Tested · Gap.** The [firmware link](../../rattle/compiler/backend/codegen/src/program.rt)
selects `Starter::FirmwareQ35` via `link_calling` and `unproved_runtime`.
The [CLI gate](../../rattle/compiler/cli/src/arguments.rt) forbids verdicts.
The [loader](BOUNDARIES.md) enforces W^X during stage execution, installs
exception gates and trusts the host manifest. Linux gets temporary writable
executable memory for decompression at handoff. Successful boots cannot
establish the target property.

## Proof order

**Assumed · Proposed obligations.** Each row depends on the preceding rows.
Start the pure range and table lemmas in parallel with the machine model.

| Order | Scope | Acceptance condition |
|---|---|---|
| 1 | Reset and early initialization | Specify reset registers, ROM fetches, A20, RAM availability, exceptions, BSP/AP scheduling, MMIO and DMA. Prove the assembled reset bytes establish the GDT, paging, CPU state and disjoint stacks before any compiled instruction. Bound polling and define all fault exits |
| 2 | Physical memory ownership | Prove segment bounds, zero fill, single relocation, stack reserve, table allocation and temporary mappings. Establish non-overlap before the first write. Prove the E820 transformation excludes firmware, device, AP and reserved ranges while live. Separate executable pages from writable ones |
| 3 | Input and table integrity | Model immutable snapshots, checked device lengths and DMA ownership. Prove the disk request and completion rules, digest implementation against its specification and continuity from measurement to execution. State the digest trust assumption. Prove ACPI and SMBIOS lengths, graph bounds, checksums and hardware consistency. Treat AML semantics as a separate obligation |
| 4 | OS handoff | Prove bzImage bounds, relocation, zero page, E820, command line, AP parking and DMA quiescence. Show every reachable successful exit satisfies the [Linux 64-bit entry contract](https://docs.kernel.org/arch/x86/boot.html) and every rejection path prevents kernel entry |
| 5 | Composition and release | Define a firmware launch and device trace beside the Linux process theorem. Prove the Q35 starter, runtime, generated instructions, assembly and packed ROM refine that trace. Bind the proof to the released bytes and check that stale evidence fails the build |

## Current obligations

| Row | Proved at MIR | Tested or trusted gap |
|---|---|---|
| 1 | Reset displacement, A20 control bits, AP stack spacing | Packed instruction checks and 64 gate descriptors. Instruction semantics, mode transitions, pre-IDT faults and AP scheduling remain trusted |
| 2 | Segment intervals, sizes and entry. W^X across snapshot leaves. Ordered, disjoint E820 bytes and required Q35 reservations | Active root, snapshot fidelity, copies, relocations, physical ownership and E820 lifetime remain open |
| 3 | Length gates, relocation fields, checksum repair, SMBIOS and RSDP sums, VirtIO chain construction and completion readback, [SHA-256 equivalence](SHA256.md), [final ACPI graph](COVERAGE.md), startup mask and ECAM agreement on supplied bytes | Device effects, AML, later writes, pin provenance and continuity remain open |
| 4 | Final E820 validation, bzImage payload and init_size bounds, clear operations and minimal execution window for the serialized init_size | Probe tests the entry registers and selected bytes. Actual transfer, parking and DMA shutdown remain trusted |
| 5 | None for the ROM | [Scope only](VERDICT_PLAN.md). Hashes and static tests supply reproducibility evidence. The CLI rejects firmware verdicts |

## Evidence

- **Assumed** · Require reviewed contracts, explicit environmental assumptions,
  no unexplained axioms, isolated proof replay from source and independent
  review of the trusted code. Use the [upstream recheck procedure](../../rattle/bootstrap/recheck/README.md)
  for supported claims. A firmware rechecker still needs implementation.
- **Assumed** · Maintain counterexamples for boundary arithmetic, aliasing,
  malformed tables, short reads, post-check mutation, missing CPUs and wrong
  entry registers. Retain QEMU traces and physical tests alongside the proofs.
- **Assumed** · Stage A needs a named assumption for every openSIL effect.
  Stage B removes an assumption only when the replacement and its hardware
  model are checked and the final link no longer includes that C path.
