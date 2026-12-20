/* SPDX-License-Identifier: Apache-2.0 */

/* Q35 host bridge and ICH9 LPC. Enable ECAM before QEMU generates ACPI. */
.set MAIL, 0x8050
service:
    push %rbx
    push %rcx
    push %rdx
    push %rsi
    push %rdi
    push %r8
    push %r9
    push %r10
    push %rbp
    mov %rsp, %rbx
    and $-16, %rsp
    sub $16, %rsp
    mov %rbx, (%rsp)
    call stage
    mov (%rsp), %rsp
    pop %rbp
    pop %r10
    pop %r9
    pop %r8
    pop %rdi
    pop %rsi
    pop %rdx
    pop %rcx
    pop %rbx
    ret

chipset:
    movw $0x3f8, 0x400
    movw $0x9f00, 0x40e           # 4 KiB EBDA just below the VGA window
    movw $636, 0x413
    movb $4, 0x9f000
    mov $0xcf8, %dx
    mov $0x80000060, %eax
    outl %eax, %dx
    mov $0xcfc, %dx
    mov $0xb0000001, %eax
    outl %eax, %dx
    mov $0xb0000000, %esi
    cmpl $0x29c08086, (%rsi)
    jne fw_error
    # Compare the first 16 bytes via both PCI configuration paths before Linux claims ECAM.
    xor %ecx, %ecx
1:
    mov $0xcf8, %dx
    lea -0x80000000(%rcx), %eax
    outl %eax, %dx
    mov $0xcfc, %dx
    inl %dx, %eax
    cmp %eax, (%rsi,%rcx)
    jne fw_error
    add $4, %ecx
    cmp $16, %ecx
    jb 1b
    movb $0x30, 0x90(%rsi)        # F-segment RAM for the firmware entry points
    lea 0xf8000(%rsi), %rdi
    cmpl $0x29188086, (%rdi)
    jne fw_error
    movl $0x601, 0x40(%rdi)
    movb $0x80, 0x44(%rdi)
    movl $0xfed1c001, 0xf0(%rdi)
    movl $0x0b0b0a0a, 0x60(%rdi)
    movl $0x0b0b0a0a, 0x68(%rdi)
    mov $0x4d1, %dx
    mov $0x0e, %al
    outb %al, %dx
    mov $0x604, %dx
    mov $1, %ax
    outw %ax, %dx                  # SCI_EN, no SMM service
    call pci
    call cache_ram
    ret

/* One root bus, no bridges. Keep the inventory for Rattle at 0x30000. */
pci:
    mov $0xb0000000, %esi
    mov $0xc0000000, %r8d
    mov $0xc000, %r9d
    mov $0x30004, %edi
    movl $0, 0x30000
next_function:
    cmpw $0xffff, (%rsi)
    je advance
    testb $0x7f, 0xe(%rsi)
    jnz fw_error
    mov %esi, %eax
    shr $12, %eax
    and $255, %eax
    stosl
    mov (%rsi), %eax
    stosl
    mov 8(%rsi), %eax
    stosl
    incl 0x30000
    movw $0, 4(%rsi)              # sizing requires disabled BAR decoding
    xor %r10d, %r10d
    mov $0x10, %ecx
next_bar:
    movl $-1, (%rsi,%rcx)
    mov (%rsi,%rcx), %eax
    movl $0, (%rsi,%rcx)
    test %eax, %eax
    jz bar_done
    test $1, %al
    jnz io_bar
    mov %eax, %edx
    mov %eax, MAIL+4
    mov %r8d, MAIL+8
    movl $2, MAIL
    call service
    cmp $1, %al
    jne fw_error
    mov MAIL+12, %ebp
    mov MAIL+16, %r8d
    mov %ebp, (%rsi,%rcx)
    or $2, %r10d
    test $4, %dl
    jz bar_done
    add $4, %ecx
    cmp $0x28, %ecx
    jae fw_error
    movl $0, (%rsi,%rcx)
    jmp bar_done
io_bar:
    mov %eax, MAIL+4
    mov %r9d, MAIL+8
    movl $3, MAIL
    call service
    cmp $1, %al
    jne fw_error
    mov MAIL+12, %ebp
    mov MAIL+16, %r9d
    mov %ebp, (%rsi,%rcx)
    or $1, %r10d
bar_done:
    add $4, %ecx
    cmp $0x28, %ecx
    jb next_bar
    mov %r10w, 4(%rsi)
advance:
    add $4096, %esi
    cmp $0xb0100000, %esi
    jb next_function
    ret

tables:
    read_item 5, INFO+48, 2
    fetch linker, 0x40000, 65536, 24
    fetch acpi, 0x7fe00000, 524288, 28
    fetch rsdp, 0xf0000, 256, 32
    fetch smbios, 0x7ff00000, 1048576, 36
    fetch anchor, 0xf0100, 256, 40
    call start_aps
    # Snapshot both PCIEXBAR words after enumeration.
    mov $0xb0000060, %esi
    mov (%rsi), %eax
    mov %eax, 0x80b0
    mov 4(%rsi), %eax
    mov %eax, 0x80b4
    mov manifest+4(%rip), %eax
    neg %eax
    mov %eax, INFO+44
    ret

linker: .asciz "etc/table-loader"
linker_end:
acpi: .asciz "etc/acpi/tables"
acpi_end:
rsdp: .asciz "etc/acpi/rsdp"
rsdp_end:
smbios: .asciz "etc/smbios/smbios-tables"
smbios_end:
anchor: .asciz "etc/smbios/smbios-anchor"
anchor_end:

/* Q35 reset leaves all MTRRs disabled. Linux propagates the BSP setup to APs. */
cache_ram:
    mov $1, %eax
    cpuid
    test $0x1000, %edx
    jz fw_error
    mov $0xfe, %ecx
    rdmsr
    test $0x100, %eax
    jz fw_error
    movzbl %al, %r11d

    mov $0x80000008, %eax
    cpuid
    mov %al, %cl
    mov $1, %r10
    shl %cl, %r10
    dec %r10
    mov %cr0, %r12
    mov %r12, %rax
    or $0x40000000, %rax
    mov %rax, %cr0
    wbinvd
    mov %cr3, %rax
    mov %rax, %cr3
    mov $0x2ff, %ecx
    xor %eax, %eax
    xor %edx, %edx
    wrmsr

    # Fixed ranges below 640 KiB get WB. Leave VGA and the BIOS hole UC.
    mov $0x06060606, %eax
    mov %eax, %edx
    mov $0x250, %ecx
    wrmsr
    mov $0x258, %ecx
    wrmsr

    mov $0x200, %ecx
    xor %r8d, %r8d
    mov $0x80000000, %r9d
    call write_range
    mov INFO+16, %rdi
    sub %r9, %rdi
    mov $0x100000000, %r8
1:
    # Largest aligned power-of-two range within the remaining high RAM.
    mov %r8, %r9
    neg %r9
    and %r8, %r9
2:
    cmp %rdi, %r9
    jbe 3f
    shr %r9
    jmp 2b
3:
    call write_range
    add %r9, %r8
    sub %r9, %rdi
    jnz 1b

    mov $0x2ff, %ecx
    mov $0xc00, %eax
    xor %edx, %edx
    wrmsr
    wbinvd
    mov %cr3, %rax
    mov %rax, %cr3
    mov %r12, %cr0
    ret

write_range:
    test %r11d, %r11d
    jz fw_error
    dec %r11d
    mov %r8, %rdx
    shr $32, %rdx
    mov %r8d, %eax
    or $6, %eax
    wrmsr
    inc %ecx
    mov %r9, %rax
    neg %rax
    and %r10, %rax
    mov %rax, %rdx
    shr $32, %rdx
    or $0x800, %eax
    wrmsr
    inc %ecx
    ret

/* Q35 KVM exposes consecutive xAPIC IDs for this one-socket topology. */
.set AP_VECTOR, 0x60
.set READY, INFO+52
.set STARTED, 0x804c
start_aps:
    mov $1, %eax
    cpuid
    shr $24, %ebx
    jnz fw_error
    movl $1, STARTED
    movzwl INFO+48, %ebx
    cmp $2, %ebx
    jb fw_error
    cmp $8, %ebx
    ja fw_error
    movl $1, READY
    lea trampoline(%rip), %rsi
    mov $(AP_VECTOR << 12), %edi
    mov $(trampoline_end - trampoline), %ecx
    rep movsb
    mov $0xfee00000, %edi
    movl $0x1ff, 0xf0(%rdi)
    mov $0xcc500, %eax
    call send_ipi
    mov $0xc8500, %eax
    call send_ipi
    mov $(0xc0600 | AP_VECTOR), %eax
    call send_ipi
    mov $10000000, %ecx
1:
    cmp %ebx, READY
    je 2f
    pause
    loop 1b
    jmp fw_error
2:
    ret

send_ipi:
    mov %eax, 0x300(%rdi)
    mov $1000000, %ecx
1:
    testl $0x1000, 0x300(%rdi)
    jz 2f
    pause
    loop 1b
    jmp fw_error
2:
    # Let the emulated interrupt controller settle for 200 us on the PM timer.
    mov $0x608, %dx
    inl %dx, %eax
    mov %eax, %esi
    mov $100000, %ecx
3:
    inl %dx, %eax
    sub %esi, %eax
    and $0xffffff, %eax
    cmp $716, %eax
    jae 4f
    loop 3b
    jmp fw_error
4:
    ret

.code16
trampoline:
    cli
    cld
    lgdtl %cs:(ap_descriptor - trampoline)
    mov %cr0, %eax
    or $1, %eax
    mov %eax, %cr0
    ljmpl $8, $ap32
ap_descriptor:
    .word gdt_ptr - gdt - 1
    .long gdt
trampoline_end:

.code32
ap32:
    mov $16, %eax
    mov %eax, %ds
    mov %eax, %es
    mov %eax, %ss
    mov $1, %eax
    cpuid
    shr $24, %ebx
    test %ebx, %ebx
    jz failed
    cmp $7, %ebx
    ja failed
    shl $12, %ebx
    lea 0x61000(%ebx), %esp
    lidt idt32_ptr
    mov $0x620, %eax
    mov %eax, %cr4
    mov $0x1000, %eax
    mov %eax, %cr3
    mov $0xc0000080, %ecx
    rdmsr
    or $0x900, %eax
    wrmsr
    mov %cr0, %eax
    and $0x9fffffff, %eax
    or $0x80010000, %eax
    mov %eax, %cr0
    ljmp $24, $ap64

.code64
ap64:
    lidt idt_ptr(%rip)
    call cache_ram
    mov $1, %eax
    cpuid
    shr $24, %ebx
    lock btsl %ebx, STARTED
    jc fault
    lock incl READY
1:
    hlt
    jmp 1b
