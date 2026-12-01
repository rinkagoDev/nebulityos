; NebulityOS - embeds the Freedoom IWAD directly into the kernel binary.
;
; doomgeneric (and the DOOM engine underneath it) expects to open its IWAD
; through an ordinary fopen()/fread()/fseek() file handle. NebFS, our own
; filesystem, caps files at 1 MiB across 16 slots - nowhere near enough for
; a ~27 MiB IWAD - so this file never touches NebFS at all. `incbin` pulls
; the raw WAD bytes straight into the kernel image at link time, and
; kernel/doomshim.cpp's fopen() special-cases the "freedoom1.wad" path to
; hand back a FILE* that reads directly out of this embedded range (no
; 28 MiB heap copy, no filesystem involved).
;
; Freedoom is BSD-licensed and redistributable; see kernel/doomwad/.

section .rodata
align 16

global g_doomWadStart
global g_doomWadEnd
global g_doomWadSize

g_doomWadStart:
    incbin "kernel/doomwad/freedoom1.wad"
g_doomWadEnd:

g_doomWadSize: dq g_doomWadEnd - g_doomWadStart
