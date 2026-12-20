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
| Linux parameters and copies | 0 | 0 | 126 | physical slices, nonaliasing, header and E820 checks |
| Platform and tables | 0 | 0 | 133 | physical slices, DMA snapshots, E820, PCI |
| Kernel digest | 0 | 98 | 0 | SHA-256 implementation and trusted pin |
| Reset and paging | 0 | 0 | 166 | reset state, ROM, scratch RAM, CPU features |
| Input and handoff | 0 | 0 | 159 | fw_cfg, DMA, CPU state and Linux ABI |
| Chipset, PCI and SMP | 0 | 0 | 329 | Q35 devices, APIC, AP startup and parking |
| VirtIO disk | 0 | 0 | 179 | device ownership, descriptors, completion, reset |
| Host image | 0 | 0 | 109 | ELF layout, extent and kernel provenance |
| Build and evidence | 0 | 0 | 142 | Bazel graph, snapshots, cache and tool integrity |
| Q35 compiler delta | 0 | 0 | 75 | CLI, starter, fixups, stack, backend |
| Total | 309 | 98 | 1418 | See boundaries below |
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
  See [security](SECURITY.md) and [obligations](PROOF_PLAN.md).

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
