; Minimal ring3 demo program for NebulityOS's new userland support.
; Uses NebulityOS's own int 0x80 syscall convention (not real Linux ABI -
; see syscall.cpp for the two numbers it actually implements):
;   rax=1 write(rdi=fd, rsi=buf, rdx=len)
;   rax=60 exit(rdi=code)
BITS 64
section .text
global _start
_start:
    mov rax, 1
    mov rdi, 1
    lea rsi, [rel msg]
    mov rdx, msg_len
    int 0x80

    mov rax, 60
    mov rdi, 7
    int 0x80

    ; should never get here
    jmp $

section .rodata
msg: db "Hello from ring3 userland!", 10
msg_len equ $ - msg
