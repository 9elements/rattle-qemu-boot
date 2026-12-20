/* SPDX-License-Identifier: Apache-2.0 */

/* Included by reset.S after loading the Rattle stage. */
.set DMA,  0x8000
.set INFO, 0x8010
.set DIR,  0x9000

.macro read_item key, address, bytes
    mov $\key, %ax
    mov $0x510, %dx
    outw %ax, %dx
    inc %dx
    mov $\address, %edi
    mov $\bytes, %ecx
    rep insb
.endm

.macro fetch name, address, limit, offset
    lea \name(%rip), %rsi
    mov $(\name\()_end - \name), %ecx
    mov $\address, %edi
    mov $\limit, %ebx
    call read_file
    mov %eax, INFO+\offset
.endm

fw_cfg:
    read_item 0, DMA, 4
    cmpl $0x554d4551, DMA
    jne fw_error
    read_item 1, DMA, 4
    testb $2, DMA
    jz fw_error
    read_item 3, INFO+16, 8
    cmpq $0x10000000, INFO+16
    jb fw_error

#ifdef DISTRO
    mov $0x100000000, %rax
    cmp %rax, INFO+16
    jb fw_error
    shl $5, %rax
    cmp %rax, INFO+16
    ja fw_error
    mov INFO+16, %rax
    dec %rax
    test %rax, INFO+16
    jnz fw_error
    call chipset
#endif
    read_item 0x19, DIR, 4
    mov DIR, %eax
    bswap %eax
    cmp $256, %eax
    ja fw_error
    mov %eax, DIR
    shl $6, %eax
    mov %eax, %ecx
    rep insb

#ifndef DISTRO
    fetch config_name, 0x11000, 4096, 0
#endif
    fetch map_name, 0x10000, 2560, 4
#ifdef DISTRO
    movl $0, INFO+12
    call tables
    call disk
#else
    fetch kernel_name, 0x08000000, 0x04000000, 8
    fetch initrd_name, 0x0c000000, 0x03000000, 12
#endif
    ret

/* RSI/ECX name including NUL, EDI destination, EBX capacity. Return length in EAX. */
read_file:
    mov %rsi, %r8
    mov %ecx, %r9d
    mov %edi, %r10d
    mov DIR, %r11d
    mov $DIR+4, %ebp
1:
    test %r11d, %r11d
    jz fw_error
    mov %r8, %rsi
    lea 8(%rbp), %rdi
    mov %r9d, %ecx
    repe cmpsb
    je 2f
    add $64, %ebp
    dec %r11d
    jmp 1b
2:
    mov (%rbp), %eax
    mov %eax, DMA+4
    bswap %eax
    cmp %ebx, %eax
    ja fw_error
    mov %eax, %ebx
    bswap %r10
    mov %r10, DMA+8
    movzwl 4(%rbp), %eax
    or $0x0a000000, %eax     # big-endian SELECT | READ
    mov %eax, DMA
    mov $DMA, %eax
    bswap %eax
    mov $0x518, %dx
    outl %eax, %dx
    mov $1000000, %ecx
3:
    mov DMA, %eax
    test %eax, %eax
    jz 4f
    test $0x01000000, %eax
    jnz fw_error
    pause
    loop 3b
    jmp fw_error
4:
    mov %ebx, %eax
    ret
fw_error:
    mov $'F', %al
    outb %al, $0xe9
    mov $0x21, %al
    jmp exit

#ifndef DISTRO
config_name: .asciz "opt/rattle/boot"
config_name_end:
#endif
map_name: .asciz "etc/e820"
map_name_end:
#ifndef DISTRO
kernel_name: .asciz "opt/rattle/kernel"
kernel_name_end:
initrd_name: .asciz "opt/rattle/initrd"
initrd_name_end:
#endif

enter_linux:
    # Linux uses the page below the EBDA for its paging-mode trampoline.
    mov $7, %eax
    xor %ecx, %ecx
    cpuid
    test $0x10000, %ecx
    jz 2f
    mov $0x13000, %edi
    movabs $0x8000000000000003, %rax
    mov $512, %ecx
3:
    stosq
    add $4096, %rax
    loop 3b
    btrq $63, 0x134f0
    movq $0x13003, 0x3000
2:
    # Linux copies and executes its own decompressor before replacing CR3.
    mov 0x90260, %ecx
    cmp $0x201, %ecx
    jb fault
    cmp $0x7000000, %ecx
    ja fault
    add $0x1fffff, %ecx
    shr $21, %ecx
    mov $0x3040, %edi
1:
    btrq $63, (%rdi)
    add $8, %edi
    loop 1b
    mov %cr3, %rax
    mov %rax, %cr3
    # Route legacy PIT and serial interrupts to the boot CPU through LINT0.
    mov $0xfee00000, %eax
    movl $0x1ff, 0xf0(%rax)
    movl $0x700, 0x350(%rax)
    cli
    cld
    lgdt linux_gdt_ptr(%rip)
    mov $0x18, %eax
    mov %eax, %ds
    mov %eax, %es
    mov %eax, %ss
    xor %eax, %eax
    mov %eax, %fs
    mov %eax, %gs
    xor %ebp, %ebp
    xor %edi, %edi
    xor %ebx, %ebx
    mov $0x90000, %esi
    pushq $0x10
    pushq $0x1000200
    lretq

.balign 8
linux_gdt:
    .quad 0, 0, 0x00af9b000000ffff, 0x00cf93000000ffff
linux_gdt_ptr:
    .word linux_gdt_ptr - linux_gdt - 1
    .quad linux_gdt

#ifdef DISTRO
#include "../distro/platform.S"
#include "../distro/block.S"
#endif
