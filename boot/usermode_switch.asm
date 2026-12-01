; Ring3 entry/exit plumbing for NebulityOS's minimal Linux-app groundwork.
;
; This is a classic setjmp/longjmp-style pair (save_kernel_context /
; restore_kernel_context) plus a one-shot ring0->ring3 transition
; (enter_usermode). There is no real per-process scheduling here: only one
; user program is ever "in flight" at a time, and its exit() syscall jumps
; straight back to the C++ call site that started it, as if the function
; call had simply returned.

bits 64

section .text

; uint64_t save_kernel_context(uint64_t* buf);
;
; Saves the SysV64 callee-saved registers, the caller's stack pointer and
; its return address into buf (8 x uint64_t slots). Returns 0 the first
; time it's called normally. When restore_kernel_context() later jumps
; back to this same call site, it looks to the caller exactly like this
; function returned again -- but with whatever value restore_kernel_context
; was given.
global save_kernel_context
save_kernel_context:
    mov [rdi + 0],  rbx
    mov [rdi + 8],  rbp
    mov [rdi + 16], r12
    mov [rdi + 24], r13
    mov [rdi + 32], r14
    mov [rdi + 40], r15
    lea rax, [rsp + 8]      ; stack pointer as the caller will see it after ret
    mov [rdi + 48], rax
    mov rax, [rsp]          ; return address pushed by our own caller
    mov [rdi + 56], rax
    xor eax, eax
    ret

; [[noreturn]] void restore_kernel_context(uint64_t* buf, uint64_t value);
;
; Reloads the registers/stack/return-address saved by save_kernel_context
; and jumps back to that call site, delivering `value` as the "return
; value" of the original save_kernel_context() call (in rax, per SysV64).
global restore_kernel_context
restore_kernel_context:
    mov rbx, [rdi + 0]
    mov rbp, [rdi + 8]
    mov r12, [rdi + 16]
    mov r13, [rdi + 24]
    mov r14, [rdi + 32]
    mov r15, [rdi + 40]
    mov rcx, [rdi + 56]      ; saved return address
    mov rax, rsi             ; value becomes save_kernel_context's "return"
    mov rsp, [rdi + 48]      ; saved stack pointer (restored last)
    jmp rcx

; [[noreturn]] void enter_usermode(uint64_t entry, uint64_t userStackTop,
;                                   uint64_t codeSel, uint64_t dataSel);
;
; Builds the iretq frame that drops the CPU into ring3 at `entry`, running
; on `userStackTop`, using the given GDT selectors (already OR'd with
; RPL=3 by the caller). Never returns through the normal call/ret path --
; control leaves the kernel until a syscall or exception brings it back.
global enter_usermode
enter_usermode:
    mov ax, cx              ; dataSel (4th arg, rcx) -> ds/es/fs/gs
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax

    push rcx                 ; SS
    push rsi                 ; RSP (user stack top)
    pushfq
    pop rax
    or rax, 0x200            ; make sure IF is set in the user program
    push rax                 ; RFLAGS
    push rdx                 ; CS
    push rdi                 ; RIP (entry point)
    iretq
