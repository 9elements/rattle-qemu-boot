# Q35 firmware evidence

<!-- counts -->
| Component | Proved | Tested only | Trusted | Remaining assumptions |
|---|---:|---:|---:|---|
| Range predicate | 7 | 0 | 0 | exact containment on x86-64 |
| ACPI field bounds | 12 | 0 | 0 | checksum position and relocation width |
| SMBIOS size | 7 | 0 | 0 | exact 64 KiB encoding |
| Checksum update | 14 | 0 | 0 | slot validity, checksum algebra open |
| SMBIOS anchor and type 0 | 18 | 0 | 0 | size field proved, remaining records opaque |
| Byte access | 37 | 0 | 0 | caller bounds, endian and copy semantics |
| ACPI linking and publication | 214 | 0 | 0 | termination, bounds, graph and AML semantics open |
| E820 | 104 | 0 | 0 | successful entry count and page bounds, ownership open |
| Boot parameters | 26 | 0 | 0 | command length and initrd profile |
| Zero page | 14 | 0 | 0 | 4096 zero bytes and setup chain clearing |
| bzImage | 36 | 0 | 0 | entry coverage and copy bounds, protocol semantics open |
| SHA-256 | 53 | 0 | 0 | access bounds and termination, algorithm equivalence open |
| Digest check | 43 | 0 | 0 | exact 32-byte comparison, trusted pin and DMA |
| Adapter inputs | 41 | 0 | 0 | exact length gates, snapshot and pointer provenance trusted |
| VirtIO plan | 81 | 0 | 0 | size, capacity, descriptor fields, completion, cooperative DMA |
| PCI resources | 59 | 0 | 0 | allocation bounds and ordering, trusted BAR probes and writes |
| Linux parameters and copies | 0 | 0 | 56 | physical slices, nonaliasing, dispatch |
| Platform and tables | 0 | 0 | 75 | physical slices, DMA snapshots, PCI |
| Reset and paging | 0 | 0 | 246 | reset state, ROM, scratch RAM, CPU features |
| Input and handoff | 0 | 0 | 188 | fw_cfg, DMA, CPU state and Linux ABI |
| Chipset, PCI and SMP | 0 | 0 | 349 | Q35 devices, APIC, AP startup and parking |
| VirtIO disk | 0 | 0 | 156 | device ownership, descriptors, completion, reset |
| Host image | 0 | 0 | 112 | ELF layout, extent and kernel provenance |
| Build and evidence | 0 | 0 | 151 | Bazel graph, snapshots, cache and tool integrity |
| Q35 compiler delta | 0 | 0 | 75 | CLI, starter, fixups, stack, backend |
| Total | 766 | 0 | 1408 | See boundaries below |
<!-- counts -->

## Boundaries

* [Inventory](coverage.py) counts physical nonblank source lines including
  contracts and declarations, excluding whole-line comments and shebangs.
  Compiler counts are additions since upstream `3237c149`. Excludes tests,
  proof scripts, guest provisioning, tooling outside the listed components,
  generated code, upstream runtime, core, compiler and dependencies.
* **Proved** counts library source checked for the stated MIR contracts.
  **Tested only** counts unproved pure modules with execution tests.
  **Trusted** takes precedence for unaudited boundaries and mixed modules.
  Counts describe modules, not branch coverage. Both latter columns require trust.
* No new firmware axioms. Assume AnTT soundness, Rattle semantics, source
  lowering, core contracts, trusted toolchain, host and caches. Core is sliced
  and includes unproved modules. No firmware verdict discharges its use.
  No proof covers generated instructions, ROM bytes or device behavior.
  See [security](SECURITY.md), [obligations](PROOF_PLAN.md) and the
  [verdict scope](VERDICT_PLAN.md).

## Checked contracts

* All listed functions are total for inputs satisfying their preconditions.
  Slice access requires the indicated byte range. ACPI checks cover relocation
  width, checksum destination, command and entry bounds, and termination.
  SMBIOS checks the anchor and type 0 header and proves the ROM-size field
  encodes the supplied size. Other SMBIOS records pass through unchanged
  by inspection. Graph integrity, cross-table consistency, AML, hardware
  agreement and the resulting checksum sums remain open.
* Mutations admit the first byte past the checksum range, allow nine-byte
  relocations, encode one extra ROM block or ignore a range offset.
* Each successful E820 builder writes a count within the zero page limits
  (3–128 or 8–128). Global ownership, sorting, completeness and preservation
  through subsequent writes remain open. Clearing the page and the eight-byte
  setup chain produces all zeroes. A successful bzImage result fits both the
  source and the 112 MiB destination and covers the entry offset.
* SHA-256 loops terminate within slice bounds. The comparator accepts exactly
  equal 32-byte strings. Round, padding and serialization equivalence still
  rely on review and differential tests. No claim about collision resistance.
* Negative controls reduce the initial E820 count, accept a payload ending
  at the entry offset, poison both clear operations or invert the comparison.

* [Device contracts](../../rattle/firmware/q35/io/src/lib.rt) cover sector
  rounding, capacity, chunk bounds, descriptor destination, size and both
  LBA words, and exact completion acceptance. PCI proves window bounds,
  monotonic allocation and alignment given a valid size. Correct device
  identity, BAR probes, command flags, DMA isolation, ordering and the
  sequence of submissions remain trusted. Negative controls omit a rounding
  byte, zero the descriptor size, omit the status byte or shorten a BAR.
* The assembly adapter snapshots a single completion between requests. It
  calls a freshly loaded Rattle stage per BAR, request and final boot. Each
  invocation starts with unrelocated data. The stage takes 1 MiB less 4 KiB
  of stack to reserve room for the assembly frames.
* Firmware input gates prove exact profile and length predicates. Mutations
  admit oversized maps, mismatched kernel lengths or nine CPUs. The [unsafe
  adapters](BOUNDARIES.md) must supply the actual addresses and lengths.
  W^X, fault delivery and DMA behavior are tested or trusted.

## Replay

From the repository root with Bazelisk as `bazel`, Python 3.11+ and the patched compiler

```bash
(cd rattle && bazel build //firmware/q35:checked)
python3 firmware/q35/proof-test.py ../rattle-q35-artifacts/controls
python3 firmware/q35/coverage.py
./firmware/q35/distro/run.sh diagnose
```

The run scripts first build current proofs. The separate Linux ROM builder
requires an up-to-date Bazel action graph, including the raw theorem. The
manifest binds the typed theorem, contracts, interfaces, objects, local source,
proofs and compiler from that graph. It verifies and snapshots the prebuilt
objects beside the interfaces for the baseline link. A stale input or missing
proof aborts that step. This relies on trusted build actions and a stable
workspace. It gives no protection against a malicious builder.

After reviewing new modules, proof controls and test logs, update the inventory
and run `python3 firmware/q35/coverage.py --write` with each change.
