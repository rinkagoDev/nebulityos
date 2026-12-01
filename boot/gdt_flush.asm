; Loads a new GDT pointer and reloads every segment register to point at
; our new flat kernel code/data selectors (0x08 / 0x10).
;
; 64-bit System V: the first (only) argument arrives in rdi, not on the
; stack - the 32-bit build's "mov eax, [esp+4]" doesn't apply here at all.
global gdt_flush

section .text
gdt_flush:
    lgdt [rdi]

    mov ax, 0x10        ; kernel data selector
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov ss, ax

    ; A far jump can't take a register target directly in long mode the
    ; way the 32-bit "jmp 0x08:.reload_cs" could; push the far-return
    ; frame (selector + absolute 64-bit target address) by hand and
    ; retf into it instead - this still reloads CS with the kernel code
    ; selector, which is the whole point.
    lea rax, [rel .reload_cs]
    push 0x08
    push rax
    o64 retf
.reload_cs:
    ret
