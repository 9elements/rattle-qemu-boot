/* SPDX-License-Identifier: Apache-2.0 */

/* Minimal bzImage-shaped fixture. The protected-mode image begins at 0x400. */
.text
.code64
.org 0x1f1
.byte 1
.org 0x1f4
.long 64
.org 0x1fe
.word 0xaa55
.byte 0xeb, 0x6a
.ascii "HdrS"
.word 0x20f
.org 0x211
.byte 1
.org 0x22c
.long 0x7fffffff, 0x200000
.byte 1, 0
.word 1
.long 2047
.org 0x258
.quad 0x1000000
.long 0x100000

.org 0x600
    cmp $0x90000, %rsi
    jne failed
    mov %cs, %ax
    cmp $0x10, %ax
    jne failed
    mov %ds, %ax
    cmp $0x18, %ax
    jne failed
    pushfq
    pop %rax
    test $0x600, %eax
    jnz failed
    cmpb $3, 0x1e8(%rsi)
    jb failed
    cmpq $0x9f000, 0x2d8(%rsi)
    jne failed
    cmpl $2, 0x2f4(%rsi)
    jne failed
    cmpq $0x100000, 0x2f8(%rsi)
    jne failed
    cmpq $0xff00000, 0x300(%rsi)
    jne failed
    cmpl $1, 0x308(%rsi)
    jne failed
    cmpl $0x1000000, 0x214(%rsi)
    jne failed
    cmpl $4, 0x21c(%rsi)
    jne failed
    mov 0x218(%rsi), %edi
    cmpl $0x74736574, (%rdi)         # "test"
    jne failed
    mov 0x228(%rsi), %edi
    cmpl $0x626f7270, (%rdi)         # "probe\0"
    jne failed
    cmpw $0x65, 4(%rdi)
    jne failed
    mov $'P', %al
    outb %al, $0xe9
    mov $0x10, %al
    outb %al, $0xf4
    hlt
failed:
    mov $0x22, %al
    outb %al, $0xf4
    hlt
.org 0x800
