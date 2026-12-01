; NebulityOS — multiboot2 boot stub + 32-to-64-bit long mode trampoline.
;
; GRUB loads us in 32-bit protected mode (flat segments, paging off,
; interrupts off) per the multiboot2 spec — there IS no 64-bit multiboot2
; architecture field (only 0 = i386 and 4 = MIPS32 are defined), so every
; multiboot2 kernel starts life in 32-bit mode no matter how it's actually
; built. To run the rest of the kernel as genuine 64-bit code, THIS file
; has to do the one-time, architecture-defined dance of getting from there
; to long mode before it can hand off to kernel_main(): confirm the CPU
; actually has long mode, build a minimal identity-mapped page table
; (paging is mandatory for long mode, even though we're not using it for
; anything but the identity map right now), flip on PAE + LME + paging,
; load a GDT with a real 64-bit code segment, and far-jump into it.
;
; This one object is assembled as a single `-f elf64` file (see the
; Makefile), but NASM's `bits 32`/`bits 64` directives let one object mix
; both encodings — the _start code below really does run as 32-bit
; protected-mode instructions; only the object container format is 64-bit
; elf. This is the standard long-mode bootstrap pattern (see OSDev's
; "Setting Up Long Mode").

section .multiboot_header
align 8
multiboot_header_start:
    dd 0xe85250d6                ; multiboot2 magic
    dd 0                         ; architecture: 0 = i386 protected mode (the only option pre-long-mode)
    dd multiboot_header_end - multiboot_header_start
    dd -(0xe85250d6 + 0 + (multiboot_header_end - multiboot_header_start)) ; checksum

    ; framebuffer tag - ask GRUB for a linear graphics framebuffer so
    ; Astral can draw real pixels instead of VGA text cells. flags=1
    ; marks it optional: if the hardware/emulator can't give us a
    ; graphics mode, GRUB still boots us into plain text mode instead
    ; of refusing to boot at all. kernel/framebuffer.cpp reads back
    ; whatever mode GRUB actually picked (it may not be exactly this
    ; one) from the boot info structure.
    ;
    ; The resolution itself is a *request*, not a guarantee - GRUB/the
    ; VBE BIOS/QEMU hand back whatever they can actually do, which is
    ; also why this can't be a settings.scf toggle the OS flips at
    ; runtime: this tag is read by GRUB before our own kernel code ever
    ; gets control, and switching video modes afterward would mean
    ; dropping back out of long mode to make real-mode VBE calls - real,
    ; invasive surgery this kernel doesn't do. What CAN change it is a
    ; build-time choice: the Makefile defines FB_WIDTH/FB_HEIGHT (via
    ; `make RES=1080p`, `1440p`, `4k`, or `make RES=WxH` for any other
    ; width x height, e.g. `RES=640x480` or `RES=1366x768`)
    ; and passes them to nasm with -D; the %ifndef fallback below only
    ; matters if boot.asm is ever assembled directly, outside that.
    ; Bigger negotiated modes also buys genuinely bigger, more legible
    ; on-screen text for free - see vga.cpp's computeCellGeometry, which
    ; derives the text console's cell size straight from
    ; framebuffer_width/height divided by its 80x25 (or 80x50) grid.
    %ifndef FB_WIDTH
    %define FB_WIDTH 1920
    %endif
    %ifndef FB_HEIGHT
    %define FB_HEIGHT 1080
    %endif
    align 8
    dw 5                          ; type = framebuffer request
    dw 1                          ; flags = optional
    dd 20                         ; size of this tag
    dd FB_WIDTH                   ; requested width
    dd FB_HEIGHT                  ; requested height
    dd 32                         ; requested depth (bits per pixel)

    ; end tag
    align 8
    dw 0
    dw 0
    dd 8
multiboot_header_end:

; --- page tables for the long-mode identity map -----------------------
;
; One PML4 entry -> one PDPT with its first 4 entries filled -> 4 PD
; tables of 512 entries each, every entry a 2MiB "huge" page (PS bit)
; rather than bothering with 4KiB page tables underneath - that's the
; full 4GiB of 32-bit physical address space identity-mapped (virtual
; == physical) starting at address 0, not just the first 1GiB. That
; used to be "comfortably covering the kernel image, the heap arena,
; the framebuffer, and everything else this kernel touches" - true for
; the kernel image and heap, which really do live down in the first few
; MiB, but wrong for the framebuffer: GRUB/QEMU hand back a linear
; framebuffer that lives in a PCI BAR, which on this hardware sits up
; near the 4GiB boundary (something like 0xFD000000), nowhere near the
; first 1GiB - the very first real pixel write after enabling paging
; faulted on exactly that, with no IDT yet loaded to even report it as
; anything more specific than a silent triple-fault reboot loop. Full
; 4GiB identity map (16KiB of extra PD tables - trivial) sidesteps
; needing to know or parse the BAR's actual address at all. No
; higher-half split yet - the kernel is still linked at the same low
; 1MiB mark as the 32-bit build (see linker.ld), so "identity map" is
; all paging needs to do for now; a proper higher-half layout, and
; mapping by the real memory map instead of blanket-covering 4GiB, is
; future work once real user-space memory protection is on the table.
section .bss
align 4096
p4_table:
    resb 4096
p3_table:
    resb 4096
p2_tables:
    resb 4096 * 4         ; 4 PD tables, one per GiB, 512 entries each
align 16
stack_bottom:
    resb 65536                   ; 64 KiB kernel stack (was 16 KiB; long-mode call frames run bigger)
stack_top:
; GRUB hands the multiboot magic/info pointer to us in eax/ebx while
; we're still 32-bit - stashed here so the bits-64 code below can pick
; them back up and pass them on as kernel_main's first two SysV64 args
; (rdi/rsi) after the far jump past them.
mb_magic:
    resd 1
mb_info:
    resd 1

section .rodata
align 8
; A minimal 64-bit GDT: null, one 64-bit code descriptor, one data
; descriptor. In long mode the CPU ignores base/limit for code/data
; segments entirely (flat addressing is the only mode) - all that
; matters is the long-mode (L), present (P), and descriptor-type/
; executable/writable bits, which is why these are built from bit
; positions rather than the old base/limit/access/granularity byte
; layout gdt.cpp used for the 32-bit GDT.
gdt64:
    dq 0
.code: equ $ - gdt64
    ; bit 41 = writable(ignored for code, set anyway is fine--actually
    ;          leave clear), bit 43 = executable, bit 44 = code/data
    ;          descriptor (not system), bit 47 = present, bit 53 = L
    ;          (long mode code segment)
    dq (1 << 43) | (1 << 44) | (1 << 47) | (1 << 53)
.data: equ $ - gdt64
    ; bit 41 = writable, bit 44 = code/data descriptor, bit 47 = present
    dq (1 << 41) | (1 << 44) | (1 << 47)
.pointer:
    dw $ - gdt64 - 1
    dq gdt64

section .text
bits 32
global _start
extern kernel_main

_start:
    mov esp, stack_top
    mov ebp, esp

    mov [mb_magic], eax
    mov [mb_info], ebx

    call check_cpuid
    call check_long_mode

    call setup_page_tables
    call enable_paging

    lgdt [gdt64.pointer]
    jmp gdt64.code:long_mode_start

; --- failure paths (no CPUID / no long mode) ---------------------------
;
; Both are genuinely unexpected on anything this kernel targets (QEMU and
; any x86-64 box from the last ~20 years), so there's no graceful
; "fall back to 32-bit" - the whole rest of the kernel is now compiled as
; 64-bit code. Spell out *why* on the serial port (the one output device
; guaranteed to work with nothing initialized yet - raw port writes, no
; dependency on serial::init() having run) rather than just hanging
; silently, then halt.
;
; write_serial32: prints the nul-terminated string in esi to COM1,
; polling the line status register so it works with no prior UART setup.
write_serial32:
    push eax
    push edx
.loop:
    mov al, [esi]
    cmp al, 0
    je .done
    mov dx, 0x3FD
.wait:
    in al, dx
    test al, 0x20
    jz .wait
    mov dx, 0x3F8
    mov al, [esi]
    out dx, al
    inc esi
    jmp .loop
.done:
    pop edx
    pop eax
    ret

; Plain (non-local) labels on purpose - a dot-prefixed local label here
; would get silently rescoped to whichever non-local label precedes it,
; which is exactly the kind of mistake that's invisible until the wrong
; string prints (or an unrelated symbol gets referenced). Message data
; read by no_cpuid/no_long_mode below, each in its own non-local label.
msg_no_cpuid: db "PANIC: CPUID not available - cannot enter long mode.", 10, 0
msg_no_long_mode: db "PANIC: CPU has no long mode (not 64-bit capable).", 10, 0

no_cpuid:
    mov esi, msg_no_cpuid
    call write_serial32
    cli
.hang1:
    hlt
    jmp .hang1

no_long_mode:
    mov esi, msg_no_long_mode
    call write_serial32
    cli
.hang2:
    hlt
    jmp .hang2

; Flips EFLAGS.ID (bit 21): if the CPU lets that bit actually change,
; CPUID is supported. The standard portable test for CPUID's own
; presence, since there's nothing more primitive to ask first.
check_cpuid:
    pushfd
    pop eax
    mov ecx, eax
    xor eax, 1 << 21
    push eax
    popfd
    pushfd
    pop eax
    push ecx
    popfd
    cmp eax, ecx
    je no_cpuid
    ret

; cpuid leaf 0x80000001, edx bit 29 (LM) - the architectural way to ask
; "does this CPU support IA-32e (long) mode".
check_long_mode:
    mov eax, 0x80000000
    cpuid
    cmp eax, 0x80000001
    jb no_long_mode

    mov eax, 0x80000001
    cpuid
    test edx, 1 << 29
    jz no_long_mode
    ret

setup_page_tables:
    ; p4[0] -> p3_table, present+writable+user. The User/Supervisor bit
    ; (bit 2) has to be set at every level of the page walk (PML4, PDPT,
    ; PD) for a ring3 access to succeed, not just the final PD entry -
    ; this kernel has no per-process page tables yet (see elfload.hpp),
    ; so the whole flat identity map is marked user-accessible rather
    ; than carving out a separate user range.
    mov eax, p3_table
    or eax, 0b111
    mov [p4_table], eax

    ; p3[0..3] -> the 4 PD tables, one per GiB of the 4GiB we're
    ; mapping, each present+writable+user.
    xor ebx, ebx
.map_p3_table:
    mov eax, 4096
    mul ebx                    ; eax = ebx * 4096 (byte offset into p2_tables)
    add eax, p2_tables
    or eax, 0b111
    mov [p3_table + ebx * 8], eax

    inc ebx
    cmp ebx, 4
    jne .map_p3_table

    ; Now fill all 4 PD tables (2048 entries total) with 2MiB huge pages
    ; identity-mapping physical 0..4GiB - present + writable + huge + user.
    ; ecx counts every entry across all 4 tables (0..2047); each entry's
    ; physical address is just ecx * 2MiB, so one counter drives the
    ; whole walk without needing a nested per-table loop.
    xor ecx, ecx
.map_p2_entries:
    mov eax, 0x200000
    mul ecx
    or eax, 0b10000111
    mov [p2_tables + ecx * 8], eax

    inc ecx
    cmp ecx, 512 * 4
    jne .map_p2_entries
    ret

enable_paging:
    ; CR3 = top of the page-table hierarchy.
    mov eax, p4_table
    mov cr3, eax

    ; CR4.PAE - required before long mode can be enabled.
    mov eax, cr4
    or eax, 1 << 5
    mov cr4, eax

    ; EFER.LME (long mode enable), via the model-specific register.
    mov ecx, 0xC0000080
    rdmsr
    or eax, 1 << 8
    wrmsr

    ; CR0.PG - turns paging on. The CPU is now in "compatibility mode"
    ; (32-bit code still executing, but long mode is architecturally
    ; active) until the far jump below loads a 64-bit code selector.
    mov eax, cr0
    or eax, 1 << 31
    mov cr0, eax
    ret

bits 64
long_mode_start:
    ; Data segment registers are vestigial in long mode's flat model, but
    ; every real tutorial/reference zeroes them to the GDT's data
    ; descriptor rather than leaving the stale 32-bit selectors loaded,
    ; so this does too.
    mov ax, gdt64.data
    mov ss, ax
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax

    mov rsp, stack_top
    mov rbp, rsp

    ; SysV64 passes the first two integer args in rdi/rsi. mov into the
    ; 32-bit sub-registers (edi/esi) zero-extends into the full 64-bit
    ; register for free - exactly what we want, since the multiboot
    ; magic/info values are only ever 32 bits wide regardless of kernel
    ; bitness (GRUB itself never leaves 32-bit protected mode to produce
    ; them).
    mov edi, [mb_magic]
    mov esi, [mb_info]
    call kernel_main

    cli
.hang:
    hlt
    jmp .hang
