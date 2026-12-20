# ASRock Rack Turin bring-up plan

**Planning only.** Stay on Q35 pending separate hardware authorization.
See the [security argument](SECURITY.md) and [proof priorities](PROOF_PLAN.md).

## Target

* Archived inventory, 17 December 2026 — **ASRock Rack TURIN2D24TM3-2L+/1U12E**,
  two EPYC 9455s, [1U12E-TURIN2 family](https://www.asrockrack.com/general/productdetail.asp?Model=1U12E-TURIN2).
  `GENOA2D24TM3-2L+` can be a fallback SMBIOS string. PCB revision unknown.
  Confirm the label, revision, FRU and CPU steppings before image selection.
* AMD's [Turin openSIL release](https://raw.githubusercontent.com/openSIL/openSIL/turin_poc/README.md)
  targets reference boards. Pin a working board port, toolchain, binaries,
  licenses and recovery image. Keep restricted inputs outside this tree.
* Estimates assume an experienced team with that baseline. Engineering days
  exclude vendor waits, certification and a complete machine-checked CPU model.

## Stage A · Rattle host with openSIL C

**50–95 days, high integration risk.** Target a cold Linux boot, then a disk
distribution. Preserve the [PSP boot chain](https://doc.coreboot.org/soc/amd/psp_integration.html)
and pre-x86 ABL memory training. Validate board-specific APCB inputs and
snapshot the APOB handoff before following offsets.

### Single interface

Proposed `sil_step(phase, mailbox_offset) -> status` with a fixed-width ABI,
one audited assembly transition and a statically linked C adapter. Rattle
orders sizing, early initialization, post-PCI allocation and pre-OS calls.
Check the pinned implementation against the [OCP architecture, sections 6–7 and 9](https://www.opencompute.org/documents/firmware-architecture-specification-opensil-v1-0-pdf/).
The Q35 compiler rejects foreign images. A separate target must define the
ABI, clobbers, stack, linker layout and foreign assumptions.

**Effect inventory.** Before execution, require a manifest for every phase and
transitive callee, including indirect calls. Record exact ranges or selectors,
access widths, read/write masks, lifetimes, owners, transitions and readback
rules. Missing entries block the build. The following schema needs completion
against the pinned C binary.

| Resource | Allowed effects and checks |
|---|---|
| Code and data | Read-only text, constants, policy and copied boot records. Dedicated stack, globals, scratch and bounded persistent arena. No pointers into Rattle storage |
| Mailbox | Version, phase, generation, size and bounded arrays. Separate request and response. Offsets only. Reject errors, unknown fields, duplicates, aliasing, invalid counts, alignment, wrap or overlap |
| CPU and devices | Enumerate CPUID, MSRs, control registers, AP state, I/O ports, PCI, MMIO, fabric, timers, interrupts, DMA and reset effects. Allow only named services. Deny undeclared callbacks, flash writes, SMRAM access and arbitrary DMA |
| Every return | Quiesce devices and APs. Restore CPU state. Copy results once into owned memory. Validate RAM, topology, resources and locks against board limits and independent reads. Publish only validated values. Never retain C pointers or execute returned code |

Ring-0 C can change the checker. Keep it trusted until independently confined.
Audit the final link and device traces. Where feasible, enforce memory, I/O
and DMA restrictions outside C. Unobservable effects require a documented
trusted prerequisite or a stop. Irreversible actions need pre-call controls.
Reject unknown state before proceeding.

### Milestones

| Days | Gate | Main risk |
|---|---|---|
| 5–10 | Test malformed replies and forbidden effects against a QEMU mock. Verify all SPI regions, PSP and BIOS directories, signatures, microcode and board data offline | Image or boot policy mismatch |
| 15–25 | Demonstrate recovery. In an authorized window reach serial from x86 entry. Check trained RAM, CPU mode, cacheability and SIMD prerequisites before Rattle. Bound the early arena | Silent pre-x86 failure |
| 20–40 | Call early openSIL. Enumerate domains and bridges, allocate disjoint windows and BARs, configure interrupts and IOMMU. Run post-PCI and final phases. Check sparse APIC IDs and per-CPU microcode. Verify SMM isolation and locks or enforce SMM exclusion | Cross-socket resources, DMA and SMI state |
| 10–20 | Generate ACPI from validated topology including MADT, MCFG, SRAT, SLIT, IVRS, FADT and device AML. Check SMBIOS. Boot a pinned test image, then NVMe and NIC drivers. Compare topology, RAS, FWTS and repeated cold, warm and S5 runs to a same-board control | Incomplete platform description |

## Stage B · Native replacement

**140–300 days, very high uncertainty.** Each replacement needs a checked
contract, negative tests, state and trace comparison with Stage A and removal
of the displaced objects from the final link.

| Order | Days | Replacement and risk |
|---|---:|---|
| 1 | 20–40 | C input parsing, handoff conversion and allocation. Untrusted lengths and pointers |
| 2 | 35–75 | DMA and IOMMU policy, SMM entry or exclusion, flash protection and irreversible locks. Exposure of later stages |
| 3 | 30–65 | PCI and fabric policy, AP startup and interrupts. Cross-socket ordering and aliasing |
| 4 | 15–30 | Remaining C table providers, callbacks and diagnostics. OS topology mismatches and lingering runtime dependencies |
| 5 | 40–90 | Documented silicon sequencing and host glue. Undocumented or timing-sensitive effects may prevent removal |

Track every residual C symbol by hash, privilege, justification and removal
criterion. PSP, ABL, applicable AGESA binaries, processor microcode and device
firmware remain separate dependencies.

## Recovery gate

1. Verify programmer compatibility, voltage, routing, isolation, protection and
   all flash banks. Save two matching full reads and preserve unique board data.
2. Rehearse restoring the control on a spare or emulator. Keep independent
   power, console and programmer access. Use an emulator or verified inactive
   bank first. Preserve the sole recoverable copy.
3. On failure allow the measured cold-training interval, capture the last
   checkpoint and stop retries. With operator authorization, isolate power per
   the fixture procedure. Restore the original externally if the BMC cannot
   recover the host. Read back every region and compare before restart.
4. Verify control configuration, identity, topology and Linux boot. Retain logs.
   Halt on any mismatch or inaccessible recovery path.
