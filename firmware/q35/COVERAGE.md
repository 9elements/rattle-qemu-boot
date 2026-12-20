# Q35 firmware evidence

<!-- counts -->
| Component | Proved | Tested only | Trusted | Remaining assumptions |
|---|---:|---:|---:|---|
| Range predicate | 6 | 0 | 0 | x86-64 MIR, core contracts |
| Linux parameters and copies | 0 | 0 | 144 | physical slices, nonaliasing, header and E820 checks |
| Platform and tables | 0 | 0 | 349 | DMA snapshots, memory map, ACPI graph, SMBIOS, PCI |
| Kernel digest | 0 | 98 | 0 | SHA-256 implementation and trusted pin |
| Reset and paging | 0 | 0 | 166 | reset state, ROM, scratch RAM, CPU features |
| Input and handoff | 0 | 0 | 159 | fw_cfg, DMA, CPU state and Linux ABI |
| Chipset, PCI and SMP | 0 | 0 | 329 | Q35 devices, APIC, AP startup and parking |
| VirtIO disk | 0 | 0 | 179 | device ownership, descriptors, completion, reset |
| Host image | 0 | 0 | 109 | ELF layout, extent and kernel provenance |
| Build and evidence | 0 | 0 | 142 | Bazel graph, snapshots, cache and tool integrity |
| Q35 compiler delta | 0 | 0 | 75 | CLI, starter, fixups, stack, backend |
| Total | 6 | 98 | 1652 | See boundaries below |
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
