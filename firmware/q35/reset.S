/* SPDX-License-Identifier: Apache-2.0 */

.section .reset, "ax"
.code16
.global reset, gdt_ptr, overflow, panic
reset:
    jmp start16
    .fill 16 - (. - reset), 1, 0xff

.section .boot, "ax"
.code16
start16:
    cli
    cld
    inb $0x92, %al
    andb $0xfe, %al
    orb $2, %al
    outb %al, $0x92
    lgdtl %cs:gdt_offset
    mov %cr0, %eax
    or $1, %eax
    mov %eax, %cr0
    ljmpl $8, $protected

.balign 8
gdt:
    .quad 0, 0x00cf9b000000ffff, 0x00cf93000000ffff, 0x00af9b000000ffff
gdt_ptr:
    .word gdt_ptr - gdt - 1
    .long gdt

.code32
protected:
    mov $16, %eax
    mov %eax, %ds
    mov %eax, %es
    mov %eax, %ss
    mov %eax, %fs
    mov %eax, %gs

    # These scratch addresses must no longer alias.
    movl $0, 0x7000
    movl $1, 0x107000
    cmpl $0, 0x7000
    jne failed

    mov $1, %eax
    cpuid
    and $0x14000000, %ecx
    cmp $0x14000000, %ecx
    jne failed
    mov $7, %eax
    xor %ecx, %ecx
    cpuid
    test $32, %ebx
    jz failed

    # PML4, PDPT and four directories of 2 MiB identity mappings.
    xor %eax, %eax
    mov $0x1000, %edi
    mov $(6 * 1024), %ecx
    rep stosl
    movl $0x2003, 0x1000
    movl $0x3003, 0x2000
    movl $0x4003, 0x2008
    movl $0x5003, 0x2010
    movl $0x6003, 0x2018
    mov $0x3000, %edi
    mov $0x83, %eax
    mov $2048, %ecx
1:
    mov %eax, (%edi)
    add $8, %edi
    add $0x200000, %eax
    loop 1b

    mov $0x40620, %eax     # OSXSAVE, OSXMMEXCPT, OSFXSR and PAE
    mov %eax, %cr4
    mov $0x1000, %eax
    mov %eax, %cr3
    mov $0xc0000080, %ecx
    rdmsr
    or $0x100, %eax
    wrmsr
    mov %cr0, %eax
    and $0x9ffffff3, %eax
    or $0x80000022, %eax
    mov %eax, %cr0
    ljmp $24, $long_mode
failed:
    mov $0x13, %al
    outb %al, $0xf4
    hlt

.code64
long_mode:
    mov $0x200000, %esp
    lidt idt_ptr(%rip)
    xor %ecx, %ecx
    xor %edx, %edx
    mov $7, %eax
    xsetbv
    fninit
    ldmxcsr mxcsr(%rip)
#ifdef CONTROL
    mov $'A', %al
#else
#ifdef LINUX_BOOT
    call fw_cfg
#endif
    call stage
    jmp result

stage:
    # Each call gets fresh objects, BSS and relocations.
    # Manifest has an entry address and three (source, destination, file, memory) records.
    lea manifest+4(%rip), %rbx
    mov $3, %ebp
load:
    mov (%rbx), %esi
    mov 4(%rbx), %edi
    mov 8(%rbx), %ecx
    rep movsb
    mov 12(%rbx), %ecx
    sub 8(%rbx), %ecx
    xor %eax, %eax
    rep stosb
    add $16, %rbx
    dec %ebp
    jnz load
    mov manifest(%rip), %eax
    jmp *%rax
#endif
result:
    outb %al, $0xe9
#ifdef LINUX_BOOT
    cmp $'L', %al
    je enter_linux
    mov $0x20, %al
#else
    mov $0x10, %al
#endif
exit:
    outb %al, $0xf4
    hlt
    jmp exit

overflow:
    mov $0x11, %al
    jmp exit
panic:
    mov $0x12, %al
    jmp exit

.balign 4
mxcsr:
    .long 0x1f80

.macro gate handler
    .word \handler, 24, 0x8e00, 0xffff
    .quad 0
.endm
.balign 16
idt:
    .zero 3 * 16
    gate overflow_offset
    .zero 2 * 16
    gate panic_offset
idt_ptr:
    .word idt_ptr - idt - 1
    .quad idt

#ifdef LINUX_BOOT
#include "linux/fw_cfg.S"
#endif
