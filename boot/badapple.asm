; NebulityOS - embeds the Bad Apple!! frame sequence directly into the
; kernel binary, exactly like boot/doomwad.asm does for the DOOM IWAD.
;
; kernel/badapple/badapple_frames.bin is 6572 frames of 96x72, 1-bit-
; per-pixel video (864 bytes/frame, packed LSB-first row-major - see
; kernel/badapple/SOURCE.md for exactly how it was produced and from
; where). At ~5.4 MiB it's well past what NebFS could hold as a file
; (1 MiB/16-file cap), so - same as the WAD - it never touches the
; filesystem: `incbin` pulls it straight into the kernel image at
; link time, and kernel/badappleapp.cpp reads frames directly out of
; this embedded range.

section .rodata
align 16

global g_badappleStart
global g_badappleEnd

g_badappleStart:
    incbin "kernel/badapple/badapple_frames.bin"
g_badappleEnd:
