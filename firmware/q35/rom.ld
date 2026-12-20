/* SPDX-License-Identifier: Apache-2.0 */
OUTPUT_FORMAT(elf64-x86-64)
ENTRY(reset)
SECTIONS {
    . = 0xffffe000;
    .manifest (READONLY) : { manifest = .; BYTE(0); . += 63; }
    .boot : { *(.boot) }
    gdt_offset = gdt_ptr & 0xffff;
    overflow_offset = overflow & 0xffff;
    panic_offset = panic & 0xffff;
    fault_offset = fault & 0xffff;
    failed_offset = failed & 0xffff;
    .reset 0xfffffff0 : { *(.reset) }
    /DISCARD/ : { *(.note*) *(.comment*) *(.eh_frame*) }
}
ASSERT(SIZEOF(.reset) == 16, "reset vector must end at 4 GiB")
