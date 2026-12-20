# Q35 firmware verdict scope

**Decision for Christian.** Keep the Linux verdict, the firmware CLI rejection
and the experimental ROM separate. Budget a local fork only if a reviewed
machine model and a minimal composition proof look feasible. No compiler
implementation or upstream submission is authorized.

## Statements

| | Existing Linux theorem | Proposed firmware theorem |
|---|---|---|
| Object | [IsBuiltFrom](../../rattle/compiler/backend/codegen/specs/Program.antt) connects verified MIR to ELF bytes. Its closed-program field implies [IsCompiledFrom](../../rattle/compiler/backend/refinement/linux/specs/Executable.antt) | Exact ROM byte string, including vector, assembly, manifest, padding, stage, fixups, kernel pin and parameters. Evidence also identifies target, assumptions, sources, MIR, compilation limits and runtime configuration |
| Initial state | Valid Linux launch, process image, host, stack and allocator assumptions, Linux calls | Immutable BIOS at the top of physical memory, x86 reset registers and hidden CS state, Q35 RAM and holes, one BSP, AP reset states, allowed CPU features, device states, DMA capabilities and initial disk policy |
| Observations | [Process behavior](../../rattle/compiler/backend/refinement/DETAILS.md), system calls, signals, resource aborts and termination | Ordered port and MMIO accesses, DMA spans and byte snapshots, device ownership changes, AP events, faults, memory permissions, debug exits and OS entry with registers and live memory |
| Result | Verified claim under the Linux model, including its permitted outcomes | Every finite prefix of every permitted execution refines the firmware trace specification. Only authorized transitions and writes occur. A rejected input cannot reach OS entry. A successful entry uses the measured payload bytes and satisfies the handoff contract |

**Proposed quantification.** For every ROM with accepted evidence and every
reset state, device response and schedule satisfying the named assumptions,
prove prefix safety above, including on divergent runs. Require progress on
valid inputs under explicit fairness, bounded response times and sufficient
resources. Distinguish timeout, trap and fail-stop from success. Model every
fresh service invocation. Specify authorized kernel bytes independently of
the digest comparison and name the digest and DMA continuity assumptions.
No root filesystem authenticity, physical hardware or side-channel claim.

## Proof dependencies

Paths below are relative to [rattle/compiler](../../rattle/compiler).

| Layer | Reuse with original hypotheses | New obligation |
|---|---|---|
| Semantics | AnTT kernel, arithmetic, pure MIR and existing library contracts | Firmware event semantics and a device/CPU simulation. The [example x86 board](../../x86-model/x86-run/docs/BOOT.md) preloads memory and lacks device memory. Linux events cannot represent DMA |
| Starter | Instruction fragments and setting/relocation lemmas whose premises still hold | [runtime/src/thread.rt](../../rattle/compiler/backend/runtime/src/thread.rt) `start_firmware`, [runtime/specs/Launch.antt](../../rattle/compiler/backend/runtime/specs/Launch.antt). Prove stack, alignment, r12–r15, rbp, once-only fixups per load, table initialization, call, AL return and faults |
| Runtime | Individual byte and table routine proofs subject to discharging their memory assumptions | Replace [IsRuntime](../../rattle/compiler/backend/runtime/specs/Object.antt) for this target. It demands Linux map, thread, signal and other routines. Prove the exact reachable closure of [unproved_object](../../rattle/compiler/backend/runtime/src/lib.rt) and exclude OS entry |
| Code generation | Local instruction and layout facts independent of the host. Recheck all premises | [program.rt](../../rattle/compiler/backend/codegen/src/program.rt) currently takes `link_calling`, unproved fills and runtime. Supply proved fills and a sibling of [IsLinked](../../rattle/compiler/backend/codegen/specs/Internal/Pieces.antt) and [executable_for](../../rattle/compiler/backend/codegen/src/compare.rt). Replace Linux launch, host, observation and refinement hypotheses throughout the reachable slice |
| Link and load | Static PIE structure and relocation arithmetic where applicable | [Loading.antt](../../rattle/compiler/backend/link/specs/Loading.antt) describes a process image. Relate [ELF bytes](../../rattle/compiler/backend/link/src/elf.rt) to physical segment copies, zeroing, permissions, assembly, reset and the final packed ROM. Prove or independently validate each translation |
| Verdict and release | Existing [proof reader](../../rattle/compiler/cli/rattle/src/proofs.rt), MIR comparison and axiom inventory as components | A distinct proof object and independent rechecker covering ROM bytes. [proved.rt](../../rattle/compiler/cli/rattle/src/proved.rt) writes Linux results. Preserve [check_firmware](../../rattle/compiler/cli/src/arguments.rt) and [link_inputs](../../rattle/compiler/cli/src/steps.rt) until the new theorem is complete. Reject stale or mixed evidence, uncovered code, unknown axioms and any changed byte |

The Linux theorems remain valid for their stated domain. None of their
process-level conclusions transfers unchanged. The current manifest and
[coverage](COVERAGE.md) are build checks, insufficient for a ROM verdict.

## Effort and stop conditions

Planning estimates in AI-assisted engineer-days. Incremental compiler and
integration work only. Assume [firmware obligations 1–4](PROOF_PLAN.md)
supply their models and proofs. Exclude creating those proofs, hardware,
upstream review and an external audit. Human specification review and
proof replay remain on the critical path.

| Stage | Days | Exit or stop criterion |
|---|---:|---|
| Model and dependency audit | 8–15 | Isolate one pure program, identify all Linux premises and agree on a nonvacuous trace. Stop if the machine model cannot express the boundary |
| Starter and restricted runtime | 20–45 | Prove a one-byte stage with success, panic and overflow. Stop if OS routines are unavoidable |
| Backend refinement and linking | 45–110 | Relate generated code and the physical load to the trace. Re-estimate if Linux dependencies require rewriting the simulation |
| ROM composition and recheck | 25–60 | Compose the earlier firmware proofs and reject byte, model and evidence mutations in isolation |
| Driver, regression and independent review | 12–30 | Preserve Linux results, negative options and reproducible verdicts. Stop on unexplained axioms, infeasible replay cost or missing review capacity |
| Total | 110–260 | Conditional range, no delivery commitment |

**Measured build costs.** Earlier builds took 27 minutes seeded and 2 h 09
clean on Overwatch, 6 h 05 clean locally. At those rates ten serialized seeded
server iterations take 4 h 30 of machine time. A local seeded iteration and
the future proof replay are unmeasured. Use cached target checks for edits,
a seeded rebuild for compiler integration and a clean independent replay
for a release. Budget additional memory and time if proof terms grow.

## Maintenance

The [pinned repository](../../README.md) describes an unmaintained research
preview closed to contributions and warns against security deployment.
Plan for a private patch series, pinned bootstrap and proof dependencies,
owners for soundness fixes, Linux differential tests and full replay after
every rebase. Acceptance upstream is unavailable under that policy.
Revisit only if the policy changes and Christian authorizes contact.
