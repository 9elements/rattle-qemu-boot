# Q35 verdict feasibility

**Stage 1 only** · 2026-12-20 · [original scope](VERDICT_PLAN.md)

**Tested** means inspected at `qemu-disk` commit
`b1cb576d6ac44d1f6643fd3d27f6b4cf47ddcde0` or run locally with the
isolated experiment on `q35-verdict-feasibility`. **Proved** means a named
statement accepted by AnTT under its stated dependencies. **Assumed**
covers proposed specifications, engineering judgments and estimates.
A heading's label applies until a more specific label.

## Decision · Assumed

| Investment | Recommendation | Evidence and gate |
|---|---|---|
| Compiler fork | **No-go for a full fork now** | Even the constant program has a Linux loader in its checked theorem. The starter proof relies on a kernel transition. No proof connects this image to physical execution. Reconsider after a reviewed reset-to-stage model, a feasible store-ordering argument and a budget for independent replay and maintenance. |
| Machine model | **Go with changes** | Extend the existing CPU semantics behind a small QEMU board interface. First require a witness from actual reset through the high ROM jump and port 92, then a checked run to the byte exit. Stop if that requires assuming the instruction effects under test. Budget the disk and AP extension separately. |

**Tested.** [Coverage](COVERAGE.md) remains 1,464 proved, 0 tested only,
1,517 trusted. The proposed model targets obligations for 307 reset/handoff and
649 device/SMP lines, plus physical access behind 90 adapter lines.
The compiler delta is 30 runtime and 45 driver/backend lines. Its significance
is the translation of all checked code. Neither proposal automatically
discharges the 396 build lines. Production code, existing proofs and CLI behavior are unchanged.
Stages 2–5 remain unstarted.

## Experiment · Tested

Use the pinned bootstrapped compiler and AnTT under `rattle/build`, a
warm Bazel dependency cache, binutils, Python 3 and QEMU 10.2.2. Run
from the checkout root.

```sh
./firmware/q35/feasibility/replay.sh ../rattle-q35-artifacts/proof/feasibility
```

[Replay](feasibility/replay.sh) writes a fresh `probe.*` directory with the
report, theorem printout, logs, images, disassembly, symbol tables and
filtered register trace. Bazel runs with `--nofetch`. The [tiny target](../../rattle/experiments/q35_byte/BUILD.bazel)
uses baseline code generation, a 1 MiB stack, 1 MiB tables and sliced core.
[Main](../../rattle/experiments/q35_byte/src/main.rt) has no arguments,
foreign code or I/O. It declares `total` and `result ≡ 82` on `x86_64-linux`.
The target and the [trace project](feasibility/antt-project.json) are
outside the firmware build. The replay checks the tiny ROM against the
recorded hash. This image is distinct from the original R regression ROM.

| Check | Result |
|---|---|
| Ordinary `rattle verdict` | Linux ELF equals the verdict output byte for byte. Process exit 82. First target build 4.744 s with warm dependencies. Changing only the body to `b'T'` fails the return goal with 84. |
| Proof inspection | `antt print …/q35_byte.verdict.cache/Program.oantt` gives sealed `Program.theorem`, `IsVerified`, x86-64, depth 80, `linux_calls`, `linux_loader`, the quoted crate and core, and `main-guarantee`. This is the program theorem consumed by the backend. |
| Existing firmware selection | Omitting `--unproved` fails with status 1 and no file. Diagnostic requires `build --unproved --baseline`. |
| Separate unproved build from the same file | Linux entry/main offsets `3040/3000` hex, firmware `3050/3010`. Linux disassembly contains 22 syscall sites, firmware contains no `syscall` or `sysenter`. Even the relative overflow branch in main changes. No MIR or byte equality between builds established. |
| Q35 TCG, max, 1 CPU, 256 MiB | Control `41` hex. Ordinary and traced tiny ROM runs each emit exactly `52` hex and exit 33. Traced run uses one instruction per translation block. |

**Proved.** The checked program guarantee includes the return postcondition
for this MIR in its Linux context. The return value is conditional on
return. The result gives no unconditional machine termination or ROM claim.

**Tested.** SHA-256 from the replay

```text
3e3a69bbdf46d3362aaa212a05a105ab92ca243cd0170ed36722a8287bc3d960  build/rattle
3ac8c2a6062a5d13302de4f167b146abb497e3cc16828987378a4f0cf99e7855  linux.elf
49240cf4ee9309620051425eeb60ee6c5158c5beaceb40058971ca86466fb070  stage.elf
c4f5622f619fe4572419136b076261c58973e3e8f4433bf4b187e8da0354eb04  tiny.rom (65536 bytes)
```

[Sample checks](feasibility/observe.py), addresses in hex

| Point | Observation |
|---|---|
| `fffffff0` | `CS=f000`, hidden base `ffff0000`, `EIP=fff0`, `EFLAGS=2`, `CR0=60000010`, `CR3=CR4=EFER=0`, A20 on. Jump to `ffffe040`. |
| `ffffe042…48` | Byte read at 92 gives 0, write gives 2. |
| `203050` | Stage entry `RSP=1ffff8`. Call at `2030c9` with `RSP=1ffff0`. |
| `203010` | Main sees `RSP=1fffe8`, `R15=101010`, `R14=RBP=0`. Immediate 52 at `20302a`. |
| `20303f → 2030ce` | Main returns 52 in RAX. Starter returns at `2030d2` with 52. |
| `ffffe2b1 / ffffe2b5` | `outb AL` to E9 with 52 and restored `RSP=200000`, then F4 with 10. |

These are filtered samples. They cannot exclude unobserved effects or
establish anything about another execution. Addresses pin this witness to
these bytes. A new layout requires a new independently reviewed binding.

## Machine model

### Reuse and gaps · Tested

| Repository evidence | Boundary |
|---|---|
| [Reset](../../x86-model/x86/antt/X86/Reset.antt) | `Machine-reset` initializes processors, a running BSP, APs waiting for SIPI, memory and empty message queues. Lines 39–40 identify a stuck first fetch with CR0.CD set **or** a non-RAM reset address. The observed boot has CD set and uses ROM. |
| [Steps](../../x86-model/x86/antt/X86/Machine/Step.antt), [labels](../../x86-model/x86/antt/X86/Machine/Label.antt), [memory](../../x86-model/x86/antt/X86/Machine/Memory.antt) | Instruction execution, processor memory and platform events, commits, exceptions, delivery, interrupts, ticks and interleaving. `device` can access RAM and `deviceInterrupt` can send a message. `closed` forbids fresh device accesses. A RAM bus master alone supplies neither CPU MMIO decoding nor VirtIO behavior. |
| [Coverage](../../x86-model/x86/docs/COVERAGE.md), [claim](../../x86-model/x86/docs/CLAIM.md), [theorems](../../x86-model/x86/docs/THEOREMS.md) | Restrictions include write-back memory, cache control, MTRR changes and memory-mapped xAPIC. Applicability also depends on translation and instruction freshness. No Q35 board correspondence, boot scheduling or bounded device service theorem found. |
| [Boot demo](../../x86-model/x86-run/docs/BOOT.md), [turns](../../x86-model/x86-run/X86Run/Boot/Turn.lean) | `Wired` and `Reached` show how to couple devices and exhibit an execution. Caches start enabled, firmware and low memory are RAM. The demo has 23 reset instructions, preloaded kernel, parameters and page tables, and x2APIC. The Linux user model starts even later. |

### Board contract · Assumed

Target two fixed profiles. **Byte** has one BSP, 256 MiB and debug devices.
**Disk** adds three APs, 32 GiB, the root bus, tables and a single active
VirtIO block queue. Model network and other PCI functions only by config
space and BAR masks. Assume they initiate no traffic before Linux.
Exclude hotplug, SMM, external NMIs, nested virtualization, AML execution
and all post-entry behavior. Fix CPU features and QEMU version per profile.
Keep TCG and KVM correspondence as separate assumptions.

Let `S = (P[], M, R, B, D, Q, T, O, phase)`. `P` contains architectural and
hidden registers, APIC state, buffers, translations, pending faults and
run/wait/halt state. `M` is byte RAM plus shadow contents, `R` immutable ROM,
`B` address decode, A20, PCI and cache settings, `D` device registers, disk
and configuration snapshots, `Q` outstanding DMA and AP messages, `T` timers,
`O` range ownership and image generation. `phase` distinguishes running,
debug exit, OS entry, reset after fault, stuck and unsupported.

* **Initial relation.** Use the observed reset tuple, CPL0, real mode, BSP
  ID 0, AP IDs 1–3 waiting, empty queues and no bus mastering. Fix relevant
  CPUID/MSR values. Quantify over all unspecified register bits and scratch
  bytes unless individually constrained. No preloaded stage or page tables.
  `R` occupies `[2^32−len(R),2^32)`, a positive 64 KiB multiple. First fetch
  is byte `len(R)−16`. The top here is the 4 GiB boundary even with high RAM.
* **Transition.** Each `S —event→ S′` services a CPU microstep, buffered
  visibility, device transfer, timer, message delivery or idle slot. Check
  permissions on fetch, page walk and access, including A/D writes. Resolve
  physical addresses through A20 and current decode before servicing.
  Keep actor, phase, PC, width, address, direction, value or byte snapshot
  on events, including DMA. Represent fences, ownership, AP state, faults,
  exits and OS entry explicitly. Split spanning accesses per instruction
  semantics. No RAM fallback for an unmapped port or hole.
* **Completeness.** Include every maximal execution. Unsupported steps,
  lost decode, permission violations outside modeled fault handling,
  triple fault, unexpected reboot and unexplained deadlock produce visible
  failure. Preserve finite terminal histories by stuttering. No path may
  disappear because an inference rule lacks a successor.
* **First extension.** Add immutable high fetch/data reads and a QEMU
  uncached-access rule for CD, including the first GDT access. Route decoded
  UC device accesses to the board exactly once with side effects and
  ordering. Restrict MTRR, cache flush and invalidation to observed sequences,
  preserve normal RAM semantics elsewhere. Require a simulation or name
  the QEMU coherence assumption for each shortcut. Include old translations,
  prefetched instructions and other CPUs when executable bytes change.
  Simply setting CD to zero in the initial state loses the witness.

### Decode, ownership and events · Assumed

All addresses below are physical hex. Intervals exclude the upper end.
Model only the accessed registers and widths from the linked stubs. Unknown
accesses fail the profile. A malformed response to an allowed access stays
in the safety domain.

| Surface | Required transitions and checks |
|---|---|
| RAM and holes | Low RAM below `a0000`, EBDA reserved from `9f000`. Decode VGA and legacy ROM windows separately. Mirror the BIOS tail in the legacy window where enabled, then switch the F segment to shadow RAM on PAM `90=30`. RAM resumes at `100000` through 256 MiB for Byte or 2 GiB for Disk. Disk adds [4,34) GiB. Keep `7fe00000…7ff00000` for ACPI NVS and the next MiB for SMBIOS. Reserve the PCI hole through 4 GiB, including ECAM `[b0000000,c0000000)`, BAR pool `[c0000000,f0000000)`, IOAPIC `fec00000`, HPET `fed00000`, chipset `fed1c000`, LAPIC `fee00000` and the ROM. E820 ownership is distinct from CPU addressability. |
| [Reset and reload](reset.S), [manifest](pack.py) | Port 92 bit 1 enables A20, bit 0 requests reset. Check non-aliasing at `7000/107000`. Track GDT, 32/64-bit IDTs, CR3 `1000`, PAE, long mode, WP, NX, XCR0=7, FP state and stack `[100000,200000)`. Initially only the last 8 KiB execute under paging. On **every** invocation revoke stage execute permission, invalidate, copy three validated file spans to `200000+vaddr`, zero tails, install R/NX, R/X, RW/NX, reload CR3, start and relocate once. Track return slots, live borrows, mailbox and freed scratch per generation. |
| [Chipset and PCI](distro/platform.S) | CF8/CFC selects config dwords. Enabled ECAM aliases the same config state. Include absent functions, BAR sizing while disabled, paired BARs, command bits, readback, PAM, LPC, IRQ routing, PM control and timer. I/O BAR allocation `[c000,10000)`. Enabled BARs determine MMIO targets. Timer reads at `608` advance modulo 24 bits. |
| [Configuration](linux/fw_cfg.S) | Selector `510`, stream `511`, bounded directory and immutable per-selection snapshot. **Also DMA**, even for disk boot. At `518` parse the big-endian descriptor at `8000`. Allow writes only to the requested bounded destination and completion field, with ordering, error and timeout. Model table data generated after ECAM setup. No kernel transport here in Disk. |
| APs | LAPIC ICR queues INIT assert/deassert and SIPI vector `60` to other CPUs. Deliver individually, execute the copied trampoline at `60000` with a separate stack per ID, then cache setup and locked updates to `STARTED=804c` and `READY=8044`. Prove unique IDs, bitmap/count agreement, AP quiescence and MADT agreement. READY precedes HLT. A counted AP must have no further conflicting effects even if still runnable. |
| Faults and exit | Record vector, error and saved state, delivery through the live IDT, escalation and reset. Pre-IDT failure cannot be called a handled exit. Port F4 payloads `13/14` identify 32/64-bit fault paths, `11/12` the long-mode breakpoint/invalid-opcode paths, `20/21` rejection/config errors and `10` Byte success. Also record every E9 byte. Host status = `2 × payload + 1`. |
| [OS transfer](linux/fw_cfg.S) | Observe actual far transfer after `L`. Require image identity against the authorized pin, exact copied bytes and lifetime, valid zero page, E820, tables, CPU inventory, disjoint live allocations, quiet DMA/APs, long mode, IF=DF=0, expected GDT/segments and CR3, RSI=`90000`, RBX=RDI=RBP=0, RIP=`1000200`. Permit temporary writable executable mappings only for the validated decompressor span starting at 16 MiB rounded to 2 MiB pages and the conditional LA57 trampoline page `9e000`. End at the first OS instruction. |

### Disk and progress · Assumed

[Disk adapter](distro/block.S) and [checked queue arithmetic](../../rattle/firmware/q35/io/src/lib.rt)

1. Model `00:01.0` BAR4 at `c0004000`, reset, feature negotiation,
   capacity, queue 0 of size 8, device status, PCI memory and bus-master
   enables. One request in flight. Snapshot descriptor reads at device
   service time. Ring `50000`, available `50100`, used `50200`, request
   `50300`, status `50310`. Track 16-bit indices separately from ring slots.
2. Publish after fences, notify, fetch a finite chain, then interleave
   payload, status, used element and index writes. Permit only the submitted
   destination within `[08000000,0c000000)`, at most 128 KiB per chunk,
   plus the owned completion fields. Require in-range sectors, chain
   0→1→2, returned ID 0, length `requested+1` and status zero for success.
   Include stale, short, malformed and timeout responses. A loop cannot
   authorize unbounded descriptor reads. Model polling and acquire ordering.
3. On success require reset acknowledgement, drained writes and revoked
   bus mastering before the hash/copy. Preserve the bytes through transfer.
   Treat authorized bytes and the pin as independent inputs. Name the pin
   provenance and digest binding assumptions. Unrestricted malicious DMA
   defeats this contract without isolation. Confinement, ordering and
   quiescence are device assumptions to validate, never inferred from a
   status read alone.
4. Safety covers every schedule. For Disk progress require valid snapshots,
   sector contents, CPU profile and sizes, fair execution **and** bounded
   service before polling limits. Include the 1M-iteration fw_cfg, ICR and
   disk reset limits, 716 PM ticks within 100k polls, 10M polls for APs and
   disk completions. Fairness alone allows a response after timeout.
   Invalid data may cause a defined fail-stop, never unauthorized entry.

## Dependency audit

**Tested.** Slice from the printed `Program.theorem` to the ordinary
baseline static binary, including the two separate conclusions of
[IsBuiltFrom](../../rattle/compiler/backend/codegen/specs/Program.antt).
Hosted libc, O3, foreign and incremental builds are outside this slice.
Rows group premises by declaration. A conditional obligation stays visible
even where the source appears never to use it.

**Assumed.** **Carry** retains a theorem with its original hypotheses.
**Restate** requires a new instance or bridge proof. **Block** means the
current conclusion or premise names the wrong machine or an absent
routine. No proposed bridge was implemented.

| Tested · dependency or premise | Assumed · disposition for Byte |
|---|---|
| [Verified](../../rattle/logic/guarantees/src/Verified.antt), [guarantee](../../rattle/logic/guarantees/src/Guarantee.antt) · generic target, limits, typed declarations, `LoadsAlone` placement, at least one `StartsWith`, correctness for every allowed start | **Carry** the definitions, integer and pure body lemmas. **Restate** the instantiation and exhibit real placement and starts. MIR placement alone is existential. |
| [Linux inputs](../../rattle/logic/linux/inputs/src/Inputs.antt) · loader eligibility, argv/env strings, pointer lists and bounds as three statics, exported IDs. Printed proof fixes these and `linux_calls` | **Block** direct use. **Restate** with a singleton input and no OS exports or calls. Recheck typing, static independence, no reachable OS builtins, loader references or indirect calls, and the same claim on the chosen MIR. An unused parameter does not change a theorem's type. |
| [Closed](../../rattle/compiler/backend/codegen/specs/Closed.antt) and `Program.program_of` · terms, methods, function bodies, statics and constants, linked for x86-64 with Linux calls. `meets` consumes Linux `IsVerified`. `is_compiled` takes closure and returns `IsCompiledFrom` with explicit `is_for_linux` | **Carry** closure checks and the no-generic, no-argument, u8 signature. **Block** both Linux conclusions. A distinct composition theorem must quantify over firmware initialization and outcomes. |
| [Proved build](../../rattle/compiler/cli/rattle/src/proved.rt) → [steps](../../rattle/compiler/backend/build/src/steps.rt) → [comparison](../../rattle/compiler/backend/codegen/src/compare.rt) · proof reader, quoted MIR, `executable_from`, `executable_for` | **Carry** exact comparison as a technique. **Restate** binding to the same approved roots, limits, data and entry. The comparison assumes `IsLinked` for the supplied link result. It cannot certify arbitrary ELF bytes. |
| [Pieces](../../rattle/compiler/backend/codegen/specs/Internal/Pieces.antt) and [definitions](../../rattle/compiler/backend/codegen/specs/Internal/Definitions.antt) · `Covers`, `HasAllCode`, `OwnsData`, origins and joins, main, limits, starts, local IDs, fills and holders | **Carry** host-independent naming, representation and coverage facts for matching objects. **Restate** address/layout hypotheses and prove all reachable functions and fills. `IsLinkOf.with_runtime` selects `WithRuntime` with `every_call` and ultimately `IsRuntimeWith`. **Block** that instantiation. |
| [Selected link](../../rattle/compiler/backend/codegen/src/program.rt) · `link_firmware_q35 → link_calling` uses `fills::unproved` and `unproved_runtime`. [Firmware runtime](../../rattle/compiler/backend/runtime/src/lib.rt) selects different objects | **Block** evidence continuity here even if the pure MIR were identical. Re-establish the object relation for exactly the selected bytes, settings, traps and byte/table helpers. The option rejection is the first visible gate. |
| [Runtime object](../../rattle/compiler/backend/runtime/specs/Object.antt) · `IsRuntime` requires start, breakpoint, UD2, map/unmap/remap, spawn, wait, wake, ignore action, settings, input bounds, permitted calls and conditional reporting | **Block** absent Linux objects even with no source calls. **Carry** matching fragment proofs under their premises. **Restate** reserve counting and bound below 2³¹, tables ≥4096, IDs/holes, helper closure, no allocation or thread path, and traps under the firmware IDT. |
| [Launch](../../rattle/compiler/backend/runtime/specs/Launch.antt), [starter](../../rattle/compiler/backend/runtime/src/thread.rt) · initial process stack, input bounds, `sysinfo`, optional vDSO clock, `getrlimit`, `rt_sigprocmask` probes, `rt_sigaction` ignoring SIGPIPE, `exit_group` | **Block** Linux start and exit. **Restate** stack base/end from the assembly call, R12 size, R13 low bound, R15 low+reserve, zero R14/RBP, aligned call, settings, once-only fixups and table creation. Prove intact return slots and AL through both returns. |
| [Function](../../rattle/compiler/backend/refinement/function/README.md), [x86](../../rattle/compiler/backend/refinement/x86/README.md) and [user step](../../rattle/compiler/backend/refinement/x86/lemmas/User/Step.antt) · single-thread `Implements`, flat memory rights and instruction subset, allowed overflow, user-machine simulation | **Carry** local instruction, arithmetic and frame facts with matching operands and rights. **Restate** privileged execution, physical aliases, interrupts, fetch freshness and no interference. **Block** process-level step transfer. A permitted overflow cannot establish output. |
| [Threads](../../rattle/compiler/backend/refinement/threads/src/Theorem.antt) · `IsLinked` quantifies over regions and functions, stubs, layout, region sizing, x86, matching calls and refusal insensitivity. `ThreadsAreCorrect` needs `IsStart` and `IsSafe` | **Restate** a single running stage with fixed memory, no spawned threads or exchanges. Prove the vacuous cases from closure. APs are board actors outside the MIR thread model. **Block** [Prepares](../../rattle/compiler/backend/refinement/threads/src/Start.antt) as written. |
| [Link](../../rattle/compiler/backend/link/src/lib.rt), [loading](../../rattle/compiler/backend/link/specs/Loading.antt) · `CanLink`, `IsStaticPie`, `FitsIn`, `WhenLoaded … HasProgram` | **Carry** static ELF and symbol arithmetic when satisfied. **Block** inferring a load from `∀ boot launch process, ProcessImage-Valid → WellFormed → …`. **Restate** and witness three physical spans, file and memory bytes, rights, relocations and entry. Include packer, ROM padding, reset vector and assembly in the final binding. |
| [Linked](../../rattle/compiler/backend/refinement/linux/lemmas/Linked.antt) · `IsLinkedAt` supplies Linux host, ABI, loading, RAM relation, registers/first mapped page, layouts, link at each placement and start | **Block** `linked_is_executable` for BIOS. **Restate** the placement and startup invariant established by this loader, including the return continuation. |
| [Settings](../../rattle/compiler/backend/refinement/linux/specs/Settings.antt) · `launched` substitutes launch arguments/environment, stack limit/default capped by task size, guard, ASLR shifts and jitter, and page-rounded overhead plus locals | **Restate** with fixed physical bounds, page sizes, table and locals consumption, service nesting and reserve. The command-line stack budget alone gives no witness of space. |
| [Executable](../../rattle/compiler/backend/refinement/linux/specs/Executable.antt) · `Launch-valid → loadable`, `HasNoWritableCode` including non-executable stack, `LocalsNeed` | **Carry** the ELF flag check and locals accounting for the same object. **Restate** page-table enforcement, permissions during loading and entry. **Block** Linux `loadable` as an existence proof. |
| `IsHost` · evidence and `Host.Valid`, SSE3/SSSE3/SSE4.1/4.2, POPCNT, LZCNT, BMI1/2, AVX/AVX2, FMA, OSXSAVE, XCR0 SSE/AVX and conditional AVX-512 | **Restate** a pinned CPUID, enabled state and instruction-subset certificate covering every reachable instruction. The reset checks test only a subset. AVX-512 is unselected here. |
| `IsHost` · SIGPIPE unblocked, loose launch, unfiltered usual `NeedsCall` uses including the five startup/exit calls, conditional `MayReach` map/advice/remap, futex, yield, clone, exit, named IO/report and clock/vDSO conditions | **Block** startup even for Byte. **Restate** exclusion of all conditional cases by reachability. No inference from scanning disassembly alone. |
| `IsStart`, `outside may_hang` and `linux_with` · completed execve, subscription to signals and thread IDs, external replies, fatal signals and kills, allocator quantified with demand paging off and `Scope-alone` | **Block** process/kernel/world. **Restate** reset, device input, adversarial schedule and owned memory with no external process or kill shortcut. |
| `IsExecutableOf.runs` takes `IsSafe`. `RunsAs` proves defined steps, instruction subset, rights, wait for mapping returns, descriptor table, `MayShow` at every prefix and `Allows` on fair never-killed runs | **Restate** safety under firmware starts, ownership transitions, prefix and whole-run simulation. **Block** the syscall, descriptor, kill and snapshot vocabulary. |
| [Claim](../../rattle/compiler/backend/refinement/linux/specs/Claim.antt) · `MeetsClaim` uses verified correctness. `RunsWell` adds claim preservation, exit postcondition, allowed panic/limit, fair un-killed explanation and conditional `ends` under totality, returning calls and stabilized counted calls | **Block** success by termination alone. **Restate** progress to the designated success event under independently defined valid inputs and fairness. Exclude early abort, overflow, panic and silent divergence. |

**Tested · Ordering dependency.** `run_main` in `runtime/src/thread.rt`
deliberately calls `ignore_broken_pipes` last. The `Prepares` proof uses
a kernel setup transition to empty the store buffer. `start_firmware`
fills tables and calls main directly. **Assumed.** A proof must allow
pending writes and prove forwarding, noninterference and ordered visibility,
or establish an existing serialization point with the required effect.
Assuming an empty buffer on entry to main would hide a proof obligation.

**Tested · External Linux assumptions.** The [refinement notes](../../rattle/compiler/backend/refinement/DETAILS.md#what-is-assumed)
also qualify correspondence with real systems. These are distinct from
record fields. **Assumed** dispositions below.

| Tested · Linux environment | Assumed · disposition |
|---|---|
| Working CPU/kernel, immutable readable image, no uprobes, available memory/swap and limits, allocation gaps, sufficient stack growth, no reliance on extra growth | **Restate** as CPU conformance, immutable ROM, coherent owned RAM, bounds, no outside writes and adequate resources. |
| Installed calls, seccomp including restart, unchanged frozen-call inputs, clocks/RDTSC and 4,088-byte vDSO bound, wait expiry, signal restrictions including inherited masks, scheduling and starvation, resource kills | **Block** as environment. **Restate** fairness and failure explicitly. Exclude unused calls by closure. |
| Open descriptors 0–2 for intended streams, no self-memory files or special-file effects, inherited descriptors/sockets, terminal, tracing, privileges and external-service restrictions | **Restate** as no process interface in the reachable slice. No file or signal assumption can justify a device read or DMA write. |

## Byte trace

**Assumed · Binding.** For the pinned tiny ROM define `run x s h` from
the board transition relation **before** checking the postcondition.
Quantify over all permitted initial scratch states and choices. Project
every maximal path, retaining every port, exception, reset, syscall, MMIO,
DMA, AP and OS transition. Preserve stage entry, the actual call target
and the matched main return with AL. Classify any additional external
effect or memory-policy violation as `other`. Ordinary instruction and
permitted private memory steps can stutter. A stuck prefix must remain
in the set of runs. A hand-picked good path or a trace synthesized from
the expected result cannot serve as this binding.

**Assumed · Domain.** Byte has no disk input. The first port 92 read
`x` ranges over all bytes. Initial A20 allows the reset fetch. The port
honors the enable bit, the debug sink accepts writes and F4 ends execution.
Assume the fixed CPU profile, coherent RAM, enough addressable physical
space, no outside writers or asynchronous interrupts, and finite service
for enabled CPU operations. A true schedule slot offers the BSP a step.
A false slot idles. Fairness means an offer after every finite prefix,
independent of whether the code succeeds. The register samples cover x=0.

**Tested · Statement.** [Lib.antt](feasibility/src/Lib.antt) defines
`Verdict run`. Its expected observation sequence, hex except the expression,
is

```text
reset(fffffff0)  in8(92,x)  out8(92,4*floor(x/4)+2)
stage(203050)    call(203010)    return(52)    out8(e9,52)    out8(f4,10)
```

* **Existence** — every byte and schedule has a history.
* **Safety** — after each step every history is a prefix of that list.
  Length never decreases. This includes unfair schedules.
* **Progress** — for every fair schedule and every history there is a
  finite step after which the complete list holds forever. Timeout, an
  incorrect return, one right byte followed by another, and a silent halt
  cannot count as success.

**Proved · Trace language only.** `consistent` supplies a safe, progressing
sample for each byte. Eight is its event count, no CPU time bound.
`no_short_run` excludes progress if all prefixes have length below eight.
`no_reject_all` derives contradiction from `Verdict run` if no history
ever equals its expected list, even if failures produce many events.
It uses the required witness at x=0 and the always-offered fair schedule.

**Tested.** `antt report --no-cache src` accepted 13 declarations and
re-elaborated 45 dependency modules. Zero holes, axioms or signature-only
admissions. `trust.clean=false` because the project enables native `nat`
(576 kernel items with native answers). Disabling it in a scratch copy
rejected the imports. The replay checks the trust report and preserves it.

**Assumed · Missing proof.** No proof instantiates `run` with Q35.
Establish step availability from the exact ROM, an accurate monitor,
and a decreasing bound between events for mode switches, counted page,
copy, relocation and table loops, main and both returns. Prove the stack
check passes (this frame proposes `1fff90` above `101010`), every reached
instruction is defined, and no permitted board behavior interferes.
These are proof goals. Assuming successful startup or absence of program
faults would make the experiment circular.

## Regressions · Tested

Run on the unmodified `qemu-disk` baseline. Outputs live outside Git.
The distro command uses the existing prepared guest images and KVM.

```sh
p=$(realpath ../rattle-q35-artifacts/proof)
./firmware/q35/test.sh "$p/feasibility/bytes"
./firmware/q35/linux.sh "$p/feasibility/host"
./firmware/q35/linux/run.sh test "$p/feasibility/debian"
./firmware/q35/distro/run.sh diagnose "$p/run"
python3 firmware/q35/coverage.py
```

| Check | Result |
|---|---|
| Q35 byte suite | Control/R/T = 41/52/54 hex, all status 33. Negative options, traps and fault checks passed. |
| Host and Debian | Exact hello, uncached stack test passed. Guest reached PID 1 with `4c`, exit 0. Probe and negative cases passed. |
| Fedora 44, 32 GiB, four vCPUs | Systemd, CPU 0–3, storage, network challenge, 5,120 MiB stress and persistence passed. 19 disk/device controls exited 65. |
| FWTS 26.07.00 | Stock strict 378 passed / 1 failed / 1 warning. With the existing [decoder correction](distro/decoder.sh), strict 379 / 1 / 0, exit 1. Linux denied MCFG through `/dev/mem` at `b0000000`. Separate isolated `iomem=relaxed` diagnostic 380 / 0 / 0, exit 0. Each had 10 aborted, 480 skipped, 11 informational. |
| Isolation | `bazel query --nofetch 'deps(//firmware/q35:checked)'` contains no experiment target. The diagnostic harness passed its expected outcomes. Strict FWTS remains red. |

## Estimates and gates · Assumed

Incremental AI-assisted engineer-days. Exclude machine implementation,
[firmware proofs 1–4](PROOF_PLAN.md), external audit and hardware from the
fork figures. Stages below are unstarted and unauthorized.

| Fork stage | Previous | Revised | Stop condition and status |
|---|---:|---:|---|
| 1 · Audit | 8–15 | Complete | **Fired for the unmodified model** at the first fetch. Pure program and non-vacuous statement demonstrated. Board extension and review remain open. |
| 2 · Starter and runtime | 20–45 | 25–55 | No unavoidable OS instruction observed in Byte. Stop if closure, initialization, ordering or overflow exclusion needs an assumed Linux service. Formal closure untested. |
| 3 · Backend and load | 45–110 | 65–145 | **Re-estimation triggered** by Linux-specific start, simulation and process loading. Allow a restricted single-thread simulation. Re-scope if local instruction proofs require a new ISA proof. |
| 4 · ROM composition | 25–60 | 35–80 | Require concrete inhabited runs, exact observer and progress, ROM/model/evidence mutation rejection. Untested. |
| 5 · Driver and review | 12–30 | 18–40 | Stop on unexplained trust, an unreproducible replay or no independent reviewers. Capacity and release replay untested. |
| Remaining fork | 102–245 | **143–320** | Conditional on reusable function proofs and a separate board model. |

**Model budget, separate.** Allow 15–35 days for a reviewed single-BSP
reset, ROM, cache and port extension with an executable reset-to-byte
witness, then 45–110 for decode, configuration DMA, one disk, APs, faults,
handoff and differential tests. **60–145 days** for model and witnesses
only. A concrete witness is weaker than a proof for all runs. QEMU source
refinement, universal firmware proofs and a replacement x86 semantics are
outside both ranges. Stop at the first failing gate if the model must
preload the result, discard bad runs, assume device correctness beyond the
named contract or silently treat MMIO as RAM.

## Open risks

* **Tested · Soundness.** The [threat model](../../rattle/docs/THREAT_MODEL.md#known-holes)
  documents stale proof caches, inferred axiom meanings, edits during
  verification, misleading contracts and unlinked library gaps.
  [Compiler limits](../../rattle/docs/THREAT_MODEL_DETAILS.md#what-the-compilers-own-proofs-say)
  include a trusted bootstrap binary, foreign checker contracts and
  front-end divergence from intended source. Even an immediate overflow
  can meet `IsBuiltFrom`. The [AnTT overview](../../antt/docs/overview.md)
  distinguishes the main checker, the proved kernel's rules and the
  unproved parts of replay. Printed statements and file comparison rely
  on the local tools.
* **Tested · Cost evidence.** [Earlier builds](VERDICT_PLAN.md) recorded
  27 min seeded and 2 h 09 clean on the build server, 6 h 05 clean locally.
  The [recheck guide](../../rattle/bootstrap/recheck/README.md) gives
  roughly another stage-1 duration for step 3 and 35 min on 16 cores,
  33 GB for the last step of its compiler example, about 41 GB with
  `KERNEL=both`. Those are reference figures. The isolated trace took
  about 1.7 s. The Linux target reused dependencies. No clean bootstrap,
  second-kernel replay, small-backend regeneration or release cost
  measurement for this experiment. `antt-core` was absent from the local
  release directory.
* **Assumed · Release gate.** Pin immutable sources, exact MIR, witnesses,
  model, toolchain and trust inventory. Rebuild without shared caches,
  recheck with both kernels and a separately written claim, regenerate
  with the small backend and compare the final bytes independently.
  Measure peak RAM and wall time before committing to a release cadence.
  Human specification review and replay time do not scale with code generation.
* **Tested · Maintenance.** The [pinned repository](../../README.md)
  describes an unmaintained research preview closed to contributions.
  **Assumed.** Budget local owners for checker and model soundness fixes,
  bootstrap reproducibility, regression infrastructure and independent
  review. Without those owners a security release is infeasible.

**Recommendation · Assumed.** Pursue the bounded QEMU model first.
Defer the compiler fork until that model demonstrates the observed reset
and byte path and the ordering, review and replay gates have owners.
