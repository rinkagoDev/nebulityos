; NebulityOS — ISR/IRQ entry stubs and the common dispatcher (64-bit).
;
; Exceptions 8, 10, 11, 12, 13, 14, 17 push a CPU error code automatically;
; every other vector doesn't, so we push a dummy 0 to keep the stack shape
; identical for every stub. Then we push the vector number and fall into
; the shared isr_common_stub, which builds the Registers struct the C++
; side expects (see interrupts.hpp) and calls isr_handler/irq_handler.
;
; Long mode has no pusha/popa (removed from the ISA entirely) and no
; "push dword" (push always operates on a full 64-bit slot here), so the
; common stub manually pushes/pops each general register instead of the
; single pusha the 32-bit version used, and the SysV64 argument - a
; pointer to the just-built Registers frame - goes in rdi (mov rdi, rsp),
; not pushed onto the stack the way the 32-bit cdecl call did it. No
; segment-register save/reload either: long mode's flat model means ds/
; es/fs/gs never actually change away from what gdt_flush already set up
; (there's no ring3 code yet to have switched them), so that whole dance
; from the 32-bit stub is simply gone rather than kept as a no-op.

extern isr_handler
extern irq_handler

%macro ISR_NOERR 1
global isr%1
isr%1:
    cli
    push 0
    push %1
    jmp isr_common_stub
%endmacro

%macro ISR_ERR 1
global isr%1
isr%1:
    cli
    push %1
    jmp isr_common_stub
%endmacro

%macro IRQ 2
global irq%1
irq%1:
    cli
    push 0
    push %2
    jmp irq_common_stub
%endmacro

ISR_NOERR 0
ISR_NOERR 1
ISR_NOERR 2
ISR_NOERR 3
ISR_NOERR 4
ISR_NOERR 5
ISR_NOERR 6
ISR_NOERR 7
ISR_ERR   8
ISR_NOERR 9
ISR_ERR   10
ISR_ERR   11
ISR_ERR   12
ISR_ERR   13
ISR_ERR   14
ISR_NOERR 15
ISR_NOERR 16
ISR_ERR   17
ISR_NOERR 18
ISR_NOERR 19
ISR_NOERR 20
ISR_NOERR 21
ISR_NOERR 22
ISR_NOERR 23
ISR_NOERR 24
ISR_NOERR 25
ISR_NOERR 26
ISR_NOERR 27
ISR_NOERR 28
ISR_NOERR 29
ISR_NOERR 30
ISR_NOERR 31

IRQ 0, 32
IRQ 1, 33
IRQ 2, 34
IRQ 3, 35
IRQ 4, 36
IRQ 5, 37
IRQ 6, 38
IRQ 7, 39
IRQ 8, 40
IRQ 9, 41
IRQ 10, 42
IRQ 11, 43
IRQ 12, 44
IRQ 13, 45
IRQ 14, 46
IRQ 15, 47

; Vector 128 (0x80) - NebulityOS's own syscall convention (see
; syscall.cpp), not a CPU exception or a hardware IRQ. Its IDT gate (see
; idt.cpp) is the only one set up with DPL=3, specifically so ring3 code
; is allowed to invoke it with `int 0x80` at all - every ISR/IRQ gate
; above stays DPL=0 (ring3 executing `int 14`, say, correctly takes a
; #GP instead of reaching our page-fault handler directly). Reuses the
; exact same isr_common_stub/isr_handler path as every other vector;
; isr_handler itself special-cases int_no==128 to dispatch into
; syscall::handle() instead of panicking (see idt.cpp).
ISR_NOERR 128

; Pushes, in order: rax, rbx, rcx, rdx, rsi, rdi, rbp, r8..r15. Since the
; stack grows down, the LAST thing pushed (r15) ends up at [rsp], so the
; Registers struct in interrupts.hpp declares its fields in exactly the
; reverse of this push order (r15 first, at offset 0, down to rax at the
; end) to line up byte-for-byte with this layout.
isr_common_stub:
    push rax
    push rbx
    push rcx
    push rdx
    push rsi
    push rdi
    push rbp
    push r8
    push r9
    push r10
    push r11
    push r12
    push r13
    push r14
    push r15

    mov rdi, rsp
    call isr_handler

    pop r15
    pop r14
    pop r13
    pop r12
    pop r11
    pop r10
    pop r9
    pop r8
    pop rbp
    pop rdi
    pop rsi
    pop rdx
    pop rcx
    pop rbx
    pop rax

    add rsp, 16   ; discard int_no + err_code (8 bytes each in long mode)
    sti
    iretq

irq_common_stub:
    push rax
    push rbx
    push rcx
    push rdx
    push rsi
    push rdi
    push rbp
    push r8
    push r9
    push r10
    push r11
    push r12
    push r13
    push r14
    push r15

    mov rdi, rsp
    call irq_handler

    pop r15
    pop r14
    pop r13
    pop r12
    pop r11
    pop r10
    pop r9
    pop r8
    pop rbp
    pop rdi
    pop rsi
    pop rdx
    pop rcx
    pop rbx
    pop rax

    add rsp, 16
    sti
    iretq

; void idt_load(uint64_t idtPointerAddr) - arg in rdi per SysV64, no
; stack-argument fetch the way the 32-bit "mov eax, [esp+4]" needed.
global idt_load
idt_load:
    lidt [rdi]
    ret
