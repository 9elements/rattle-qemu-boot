# Q35 trusted boundaries

## Page permissions

| Phase | Permissions and ownership |
|---|---|
| Reset and AP startup | No paging until CR0.PG. Trusted Q35 ROM, A20, RAM and real-mode AP trampoline at 0x60000 |
| Firmware | Supervisor identity map, CR0.WP and EFER.NXE. RAM, stack and MMIO RW/NX. Top 2 MiB read-only with only the final 8 KiB executable |
| Each stage | Revoke execute before reloading. Flush CR3. Split 2–4 MiB into 4 KiB leaves. First segment R/NX, text RX, data and BSS RW/NX. Flush again before entry. Later memory remains RW/NX |
| Linux entry after success | The kernel writes and executes its relocated decompressor. Permit RWX only at 16 MiB through validated init_size rounded up to 2 MiB (112 MiB maximum), plus 0x9e000–0x9efff on LA57 CPUs for the kernel's paging trampoline. Linux replaces the bootstrap mappings |

The loader owns 0x1000–0x7fff and 0x12000–0x13fff. Page tables remain writable.
W^X constrains accidental stores and execution. Privileged code or DMA can
change memory and defeat these permissions. No user-mode isolation or IOMMU.
The OS transition is outside the firmware W^X guarantee. Under TCG, Debian
faulted fetching 0x9e000 when that page was NX. The exception assumes this
profile's EBDA placement. Other kernel layouts need a new test.

## Fault delivery

* Protected-mode vectors 0–31 exit with guest value 19. Long-mode #BP
  exits 17 and #UD exits 18 for the compiler traps. The other 30 exit 20.
  Host statuses are 39, 35, 37 and 41. No fault path resumes.
* [Tests](faults.sh) issue all 32 long-mode software interrupts, one
  protected-mode interrupt and real NX-stack and text-write faults.
  Software delivery tests gate routing. They cannot establish delivery
  during double faults, before LIDT, while switching modes or on a corrupt
  stack. No independent IST. External interrupts stay masked.

## Unsafe interfaces

Each line is an assumed precondition and the permitted effect. The
[checked libraries](COVERAGE.md) take slices and scalar values only.
The [policy](../../rattle/firmware/q35/policy/src/lib.rt) checks the fields
before variable-length borrows, reads back both BAR outputs, checks the
combined platform result and returns a bounded copy interval and page count.
The adapters still choose the service, select the platform callback and
perform the copies. All callback and address bindings remain trusted.

| Boundary | Caller obligations and effects |
|---|---|
| Launch check | Read immutable vector bytes at 0xfffffff0 and 13 manifest words at 0xffffe000. Own the 32 KiB snapshot at [0x14000,0x1c000) through each invocation. Assume CR3 points to 0x1000 and the snapshot matches all live mappings apart from A/D bits |
| [Linux boot](linux/main.rt) | After DMA, read stable info at 0x8010. Map only checked lengths at 0x10000, 0x11000 and 128 MiB. Own the 4 KiB page at 0x90000 exclusively. The selected callback must retain no borrow. Keep the validated E820 page unchanged through Linux entry |
| Linux transfer | Source remains immutable. Own nonoverlapping destinations at 0x20000 and 16 MiB. Copy the checked command plus NUL and the checked protected payload. Write the Linux page count to the private word at 0x8048 |
| [Disk and BAR service](distro/main.rt) | Own the 28-byte mailbox at 0x8050. Read the pin at 0x8080. Device has finished the prior request before borrowing 196 aligned words at 0x50000. Check the chain before reuse, including on the last completion. Trust the fence, ordinal, queue ownership and absence of concurrent writes. Return a decision or BAR pair only |
| ACPI observations | CPU IDs 0–7, one socket. Trust CPUID and locked AP reports at 0x804c before READY. PCIEXBAR at 0xb0000060 must remain stable through the two reads copied to 0x80b0. Bit 0 enables the 256 MiB window. The adapter supplies the physical buffers named by the graph |
| Platform | Stable inventory at 0x30000 and table metadata at 0x8028. Own distinct RSDP, anchor, ACPI, FADT, XSDT, SMBIOS and parameter buffers. Read immutable commands at 0x40000. Reject invalid lengths before constructing slices |
| Kernel authentication | Device reset and bus mastering disabled. Pin and staging bytes stay unchanged until transfer. Trust pin provisioning and [specification fidelity](SHA256.md) |
| [Assembly](reset.S) | Correct manifest, writable disjoint stack and fresh image per entry. Preserve service registers and restore the caller frame. Poll only cooperative devices. APs use distinct 4 KiB stacks and remain parked. No hostile DMA or asynchronous CPU events |
