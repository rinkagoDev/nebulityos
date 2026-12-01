; NebulityOS — the actual cooperative context switch (see task.cpp), 64-bit.
;
; void context_switch(uint64_t* oldEspOut, uint64_t newEsp,
;                      void* oldFpuBuf, void* newFpuBuf);
;
; SysV64 passes oldEspOut in rdi, newEsp in rsi, oldFpuBuf in rdx,
; newFpuBuf in rcx - there's no stack-argument fetch the way the 32-bit
; cdecl version needed (that's what the old "[esp+20]"/"[esp+24]"
; arithmetic was for; it doesn't apply here at all). The six callee-
; saved GPRs are also different: the 32-bit cdecl ABI's callee-saved
; set was ebp/edi/esi/ebx, but SysV64's is rbp/rbx/r12/r13/r14/r15
; (rdi/rsi are argument registers in 64-bit - caller-saved - which is
; exactly why the register saved/restored here changed shape, not just
; width). The technique is otherwise identical to the 32-bit version:
; save the callee-saved regs onto the CURRENT stack, stash the
; resulting rsp through oldEspOut, switch rsp to newEsp, restore THAT
; stack's own saved registers, and return — into whoever called
; yield() last time, or into task_trampoline for a brand-new task (see
; task.cpp's create(), which fabricates a matching fake frame for that
; case).
;
; The two new FXSAVE/FXRSTOR calls are this file's one addition since
; fpu.cpp enabled the FPU/SSE unit (see that file's comment on why):
; fxsave writes the OUTGOING task's full x87+SSE register state (every
; general-purpose integer register this kernel has ever cared about
; before now, PLUS the float/double registers a JS number needs) into
; its own 512-byte save area, and fxrstor reloads the INCOMING task's
; state from its own - so two cooperative tasks can each be using
; floating point (or not) independently without stepping on each
; other's FPU/SSE registers across a yield(), exactly the same
; isolation the GPR push/pop below already gave the integer registers.
; fxsave happens BEFORE the GPR save/stack-switch (rdx is caller-saved
; and untouched by any of this) and fxrstor happens AFTER the GPR
; restore (rcx is likewise untouched throughout - switching rsp alone
; doesn't affect any register's VALUE, only which stack later pushes/
; pops land on) - order doesn't actually matter here since neither
; instruction touches rsp/rdx/rcx, but doing the save first and the
; restore last keeps this routine's "save everything about the old
; task, then restore everything about the new one" shape consistent
; for both register families.

global context_switch

section .text
context_switch:
    fxsave [rdx]

    push rbp
    push rbx
    push r12
    push r13
    push r14
    push r15

    mov [rdi], rsp
    mov rsp, rsi

    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp

    fxrstor [rcx]
    ret
