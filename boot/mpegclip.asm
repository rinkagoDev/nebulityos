; NebulityOS - embeds the demo MPEG-1 clip directly into the kernel
; binary, same incbin-past-NebFS's-size-cap approach as boot/doomwad.asm
; and boot/badapple.asm (see either's own comment for why). The clip
; itself (kernel/mpeg/testclip.mpg) is original, ffmpeg-synthesized test
; material (a procedural test pattern + a pure sine tone) encoded to
; genuine MPEG-1 (mpeg1video + mp2 audio) - picked specifically so this
; is a real, standards-conformant codec stream exercising the vendored
; decoder, with no licensing question to ask of anyone.
section .rodata
align 16
global g_mpegClipStart
global g_mpegClipEnd
g_mpegClipStart:
    incbin "kernel/mpeg/testclip.mpg"
g_mpegClipEnd:
