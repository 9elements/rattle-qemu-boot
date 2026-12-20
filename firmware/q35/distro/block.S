/* SPDX-License-Identifier: Apache-2.0 */

/* QEMU modern VirtIO block at 00:01.0, queue 0, split ring, one request in flight. */
.set VRING, 0x50000
.set AVAIL, VRING+0x100
.set USED, VRING+0x200
.set REQUEST, VRING+0x300
.set STATUS, REQUEST+16
.set PIN, 0x8080
.set IMAGE, 0x08000000

disk:
    mov $0xb0008000, %ebx
    cmpl $0x10421af4, (%rbx)
    jne disk_missing
    cmpl $0xc000400c, 0x20(%rbx)
    jne disk_error
    cmpl $0, 0x24(%rbx)
    jne disk_error
    # Require QEMU's common, device and notify capabilities on BAR4.
    mov $0x40, %edi
1:
    cmpb $9, (%rbx,%rdi)
    jne disk_error
    cmpb $4, 4(%rbx,%rdi)
    jne disk_error
    mov %edi, %eax
    sub $0x40, %eax
    shl $8, %eax
    cmp %eax, 8(%rbx,%rdi)
    jne disk_error
    cmpl $4096, 12(%rbx,%rdi)
    jne disk_error
    add $16, %edi
    cmp $0x80, %edi
    jb 1b
    cmpb $1, 0x43(%rbx)
    jne disk_error
    cmpb $4, 0x63(%rbx)
    jne disk_error
    cmpb $2, 0x73(%rbx)
    jne disk_error

    lea kernel_pin(%rip), %rsi
    mov $PIN, %edi
    mov $44, %ecx
    rep movsb
    mov $0xc0004000, %esi
    call disk_reset
    movb $1, 20(%rsi)
    movb $3, 20(%rsi)
    movl $1, (%rsi)
    testl $1, 4(%rsi)             # VIRTIO_F_VERSION_1
    jz disk_error
    movl $0, 8(%rsi)
    movl $0, 12(%rsi)
    movl $1, 8(%rsi)
    movl $1, 12(%rsi)
    movb $11, 20(%rsi)
    cmpb $11, 20(%rsi)
    jne disk_error
    movw $0, 22(%rsi)
    cmpw $8, 24(%rsi)
    jb disk_error
    cmpw $0, 30(%rsi)
    jne disk_error

    mov PIN+8, %r8d
    sub $4096, %r8d
    cmp $(0x04000000-4096), %r8d
    ja disk_error
    add $(4096+511), %r8d
    and $-512, %r8d
    mov 0x2004(%rsi), %eax
    shl $32, %rax
    mov 0x2000(%rsi), %edx
    or %rdx, %rax
    sub PIN, %rax
    jc disk_error
    mov %r8d, %edx
    shr $9, %edx
    cmp %rdx, %rax
    jb disk_error

    xor %eax, %eax
    mov $VRING, %edi
    mov $512, %ecx
    rep stosq
    mov $VRING, %edi
    movl $REQUEST, (%rdi)
    movl $16, 8(%rdi)
    movl $0x10001, 12(%rdi)
    movl $IMAGE, 16(%rdi)
    movl $0x20003, 28(%rdi)
    movl $STATUS, 32(%rdi)
    movl $1, 40(%rdi)
    movw $2, 44(%rdi)
    mov PIN, %rax
    mov %rax, REQUEST+8
    movw $1, AVAIL                 # poll completions with interrupts masked
    movw $8, 24(%rsi)
    movl $VRING, 32(%rsi)
    movl $AVAIL, 40(%rsi)
    movl $USED, 48(%rsi)
    movw $1, 28(%rsi)
    movw $6, 4(%rbx)
    movb $15, 20(%rsi)
    xor %r9d, %r9d
2:
    mov $0x20000, %edx
    cmp %edx, %r8d
    cmovb %r8d, %edx
    mov %edx, 24(%rdi)
    movb $0xff, STATUS
    mov %r9d, %ebp
    and $7, %ebp
    inc %r9d
    mfence
    mov %r9w, AVAIL+2
    mfence
    movw $0, 0x3000(%rsi)
    mov $10000000, %ecx
3:
    cmp %r9w, USED+2
    je 4f
    pause
    loop 3b
    jmp disk_error
4:
    lfence
    cmpl $0, USED+4(,%rbp,8)
    jne disk_error
    lea 1(%rdx), %eax
    cmp %eax, USED+8(,%rbp,8)
    jne disk_error
    cmpb $0, STATUS
    jne disk_error
    add %edx, 16(%rdi)
    sub %edx, %r8d
    shr $9, %edx
    add %rdx, REQUEST+8
    test %r8d, %r8d
    jnz 2b
    call disk_reset
    movw $2, 4(%rbx)              # revoke bus mastering before hashing or starting Linux
    mov PIN+8, %eax
    mov %eax, INFO+8
    lea parameters(%rip), %rsi
    mov $0x11000, %edi
    mov $(cmd_end-parameters), %ecx
    mov %ecx, INFO
    rep movsb
    mov %eax, 0x11008
    mov INFO+16, %rax
    mov %rax, 0x11010
    ret

disk_reset:
    movb $0, 20(%rsi)
    mov $1000000, %ecx
1:
    cmpb $0, 20(%rsi)
    je 2f
    pause
    loop 1b
    jmp disk_error
2:
    ret

disk_error:
    movw $2, 4(%rbx)
    mov $'D', %al
    jmp result
disk_missing:
    mov $'M', %al
    jmp result

kernel_pin:
    .incbin "kernel.pin"

parameters:
    .ascii "RTQ1"
    .short 3, cmd_end-cmd
    .quad 0, 0
cmd:
    .ascii "earlycon=uart8250,io,0x3f8,115200n8 console=ttyS0,115200n8 "
    .ascii "root=/dev/vda rootfstype=ext4 rw rootwait panic=-1 net.ifnames=0"
#ifdef DIAGNOSTIC
    .ascii " iomem=relaxed"
#endif
cmd_end:
