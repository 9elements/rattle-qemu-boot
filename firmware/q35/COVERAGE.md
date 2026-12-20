# Q35 firmware evidence

<!-- counts -->
| Component | Proved | Tested only | Trusted | Remaining assumptions |
|---|---:|---:|---:|---|
| Range predicate | 7 | 0 | 0 | exact containment on x86-64 |
| ACPI field bounds | 12 | 0 | 0 | checksum position and relocation width |
| SMBIOS size | 7 | 0 | 0 | exact 64 KiB encoding |
| Checksum update | 33 | 0 | 0 | sum modulo 256, one-byte frame, no writes on rejection |
| SMBIOS anchor and type 0 | 19 | 0 | 0 | size and anchor sum proved, remaining records opaque |
| Byte access | 37 | 0 | 0 | caller bounds, endian and copy semantics |
| ACPI linking and publication | 219 | 0 | 0 | RSDP sums, FADT and MADT repair, final edges checked separately, AML opaque |
| E820 | 104 | 0 | 0 | successful entry count and page bounds, ownership open |
| Boot parameters | 26 | 0 | 0 | command length and initrd profile |
| Zero page | 14 | 0 | 0 | 4096 zero bytes and setup chain clearing |
| bzImage | 37 | 0 | 0 | entry, payload and init_size bounds, protocol semantics open |
| Adapter inputs | 45 | 0 | 0 | exact length gates, snapshot and pointer provenance trusted |
| SHA-256 rounds | 73 | 0 | 0 | word schedule, constants and transitions against the functional model |
| SHA-256 blocks | 32 | 0 | 0 | feed-forward and all complete blocks in order |
| SHA-256 padding and output | 56 | 0 | 0 | suffix, bit length, final block count and byte order |
| Digest check | 19 | 0 | 0 | exact equivalence to the model, trusted FIPS transcription, pin and DMA |
| Reset, A20 and APs | 29 | 0 | 0 | jump arithmetic, port bits and stack intervals, CPU semantics trusted |
| Stage permissions | 11 | 0 | 0 | classification by segment starts, correct manifest assumed |
| Load layout | 45 | 0 | 0 | segment bounds, file lengths and entry, loader copy and zeroing trusted |
| Linux execution window | 10 | 0 | 0 | page count and ceiling, protocol and actual mappings trusted |
| Stage W^X | 42 | 0 | 0 | 512 snapshot leaves, active CR3 and CPU enforcement trusted |
| Other mappings | 48 | 0 | 0 | upper levels and W^X for RAM and ROM leaves, snapshot and page walk trusted |
| VirtIO plan | 81 | 0 | 0 | size, capacity, descriptor fields, completion, cooperative DMA |
| PCI resources | 59 | 0 | 0 | allocation bounds and ordering, trusted BAR probes and writes |
| E820 byte decoding | 17 | 0 | 0 | indices and little-endian values, core integer contracts |
| E820 entry policy | 36 | 0 | 0 | exact usable extents, valid types, no overflow, Q35 profile |
| E820 reservations | 25 | 0 | 0 | low memory, PC hole, NVS, SMBIOS, ECAM and chipset reservations |
| E820 final map | 59 | 0 | 0 | all pairs disjoint and ordered, coverage of kernel and high RAM, physical lifetime trusted |
| ACPI headers and CPUs | 36 | 0 | 0 | sums, signatures, lengths, all processor IDs and exact startup mask |
| ACPI pointers and devices | 43 | 0 | 0 | five root slots, FACS, DSDT, HPET, MCFG and WAET, trusted readback |
| ACPI graph | 28 | 0 | 0 | reachable intervals disjoint, fixed QEMU layout and physical addresses |
| Linux parameters and copies | 0 | 0 | 76 | physical slices, nonaliasing, dispatch |
| Platform and tables | 0 | 0 | 85 | physical slices, DMA snapshots, PCI |
| Reset and paging | 0 | 0 | 264 | reset state, ROM, scratch RAM, CPU features |
| Input and handoff | 0 | 0 | 186 | fw_cfg, DMA, CPU state and Linux ABI |
| Chipset, PCI and SMP | 0 | 0 | 365 | Q35 devices, APIC, AP startup and parking |
| VirtIO disk | 0 | 0 | 156 | device ownership, descriptors, completion, reset |
| Host image | 0 | 0 | 112 | ELF layout, extent and kernel provenance |
| Build and evidence | 0 | 0 | 260 | Bazel graph, snapshots, cache and tool integrity |
| Q35 compiler delta | 0 | 0 | 75 | CLI, starter, fixups, stack, backend |
| Total | 1309 | 0 | 1579 | See boundaries below |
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

* [Launch](../../rattle/firmware/q35/launch/src/lib.rt) proves the E9 target
  calculation, port 0x92 masks and distinct AP stack tops for IDs 1–7.
  The manifest predicate bounds the three source and destination intervals,
  copy lengths and file-backed executable entry. Assembly has already loaded
  the stage by the time the guest checks. The host checks against the actual
  ROM base before releasing the image.
* The two W^X contracts quantify over all 512 stage entries, 2,046 large
  RAM leaves and 512 ROM entries in the supplied snapshot. Directory indices
  1 and 2047 point to the split tables. A/D bits may vary. The Linux window
  is the least number of 2 MiB pages covering a valid init_size, at most 56.
  The [boundary](BOUNDARIES.md) names the remaining machine assumptions.
* Negative controls change the jump origin, AP stride, executable permissions,
  page alignment, entry limit and Linux rounding. Two QEMU fixtures clear
  NX separately on writable stage and RAM leaves and must return V.
  [Host controls](launch-test.py) alter the vector, entry, A20 mask,
  GDT, a gate in each IDT and the distro AP stack stride.

* All listed functions are total for inputs satisfying their preconditions.
  Slice access requires the indicated byte range. ACPI checks cover relocation
  width, checksum destination, command and entry bounds, and termination.
  The [sum](../../rattle/firmware/q35/ranges/specs/Lib.antt) is ordinary
  addition over a list of bytes. The repair leaves the selected interval
  summing to zero modulo 256 and can change only its checksum byte. A
  rejected repair leaves the entire buffer unchanged. These guarantees
  apply to each call, including subranges inside larger buffers.
* Successful installation implies zero residues for the SMBIOS anchor and
  both the 20-byte and 36-byte RSDP. The individual FADT and MADT writers
  also prove zero residue on success. The separate graph check reads back
  the final bytes after all ACPI writes.
  SMBIOS type 0 encodes the supplied ROM size. Other records remain opaque.
  [Host tests](table-test.rt) exercise 1,331 slot and interval combinations
  plus a valid and a malformed SMBIOS length.
* Mutations admit the first byte past the checksum range, allow nine-byte
  relocations, encode one extra ROM block or ignore a range offset.
  Further mutations bias the sum, omit a byte from the anchor checksum
  and return a zero execution extent on a successful kernel parse.
* Each successful E820 builder writes a count within the zero page limits
  (3–128 or 8–128). A separate [validator](../../rattle/firmware/q35/memory/src/lib.rt)
  reads the final 4 KiB page after bzImage preparation. Its [specification](../../rattle/firmware/q35/memory/specs/Lib.antt)
  decodes the count at 488 and every 20-byte record starting at 720.
  Acceptance implies positive lengths, no overflow, and for every pair
  i < j the end of i is at most the start of j. Usable entries are limited
  to the specified Q35 RAM intervals. Entry 2 covers the kernel workspace.
  The large profile requires high RAM and the exact NVS, SMBIOS, ECAM
  and chipset reservations. Unlisted ranges can remain holes.
* [ACPI graph](../../rattle/firmware/q35/memory/specs/Lib.antt) fixes the
  QEMU 10.2.2 layout. Both roots point to the same five typed tables in
  order. The FADT has null legacy links and full-width links to FACS and
  DSDT. Lengths and offsets give disjoint intervals within the table arena,
  followed by separate FADT and XSDT slots. All reachable SDTs and both
  RSDP sums pass. The MADT lists exactly the enabled xAPIC IDs in the
  startup mask. MCFG describes segment 0, buses 0–255 at the read-back
  256 MiB ECAM base. Other layouts fail closed. AML remains opaque.
* The large profile checks the zero-page RSDP pointer and excludes
  [0x9f000,1 MiB) and [0x7fe00000,4 GiB) from every type 1 interval.
  Those holes cover persistent tables, ECAM, PCI MMIO, chipset, APICs,
  HPET and ROM. Firmware scratch is reclaimable on takeover. Its lifetime,
  actual addresses, AP reports, PCIEXBAR reads and absence of later DMA
  remain assumptions. No proof covers Linux's use of the tables.
* Memory controls change byte order, admit reserved RAM, alter the NVS type
  or skip the overlap check. Host cases cover both valid profiles, count
  overflow, adjacent ranges, overlap, address overflow, missing high RAM
  and a reservation relabeled usable. Graph tests repair checksums on
  malformed links, lengths, signatures and processor entries. They also
  change the observed CPU mask and ECAM base independently.
* Clearing the page and the eight-byte
  setup chain produces all zeroes. A successful bzImage result fits both the
  source and the 112 MiB destination and covers the entry offset.
  The returned init_size covers the payload. The adapter checks agreement
  with the zero page before handing the extent to the page-count function.
* [SHA-256](SHA256.md) proves the complete comparison against a functional
  specification for every input within the kernel size limit. Model fidelity,
  pin provisioning and continuity through the copy still require trust.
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

## Controls on 20 December 2026

| Checked library | Rejected source mutations | Stale source rejections | Missing or stale artifacts |
|---|---:|---:|---:|
| ranges | 14 | 14 | 8 |
| sha | 5 | 5 | 8 |
| io | 4 | 4 | 8 |
| launch | 7 | 7 | 8 |
| memory | 10 | 10 | 8 |

Each source mutation first failed the freshness check, then failed its
named proof obligation on rebuild. Artifact cases delete or replace the
theorem, typed theorem, interface and object in a temporary Bazel package.
These are per-library runs. The [Linux probe](linux/README.md) and
[Fedora tests](distro/README.md) use the combined objects.

## Replay

From the repository root with Bazelisk as `bazel`, Python 3.11+ and the patched compiler

```bash
(cd rattle && bazel build //firmware/q35:checked)
python3 firmware/q35/proof-test.py ../rattle-q35-artifacts/controls
python3 firmware/q35/coverage.py
./firmware/q35/test.sh
./firmware/q35/linux.sh ../rattle-q35-artifacts/host
./firmware/q35/linux/run.sh test
./firmware/q35/distro/run.sh diagnose
```

The run scripts first build current proofs. The separate Linux ROM builder
requires an up-to-date Bazel action graph, including the raw theorem. The
manifest binds the typed theorem, contracts, interfaces, objects, local source,
proofs and compiler from that graph. It verifies and snapshots the prebuilt
objects beside the interfaces for the baseline link. A stale input or missing
proof aborts that step. This relies on trusted build actions and a stable
workspace. It gives no protection against a malicious builder.

[Launch checks](launch.py) reproduce the image, compare selected opcodes,
GDT and both IDTs, then run a host adapter against the same checked launch
object on the packed vector, manifest, all 256 port values and AP IDs.
`*.rom.evidence.json` records hashes. The adapter, instruction matching and
hashes are trusted build tests. See [remaining obligations](PROOF_PLAN.md).

After reviewing new modules, proof controls and test logs, update the inventory
and run `python3 firmware/q35/coverage.py --write` with each change.
