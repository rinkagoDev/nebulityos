; NebulityOS - embeds the demo Motion JPEG (AVI) clip into the kernel
; binary (see boot/mpegclip.asm's own comment for why incbin, same
; reasoning here). The clip (kernel/mpeg/testclip_mjpeg.avi) is
; original, ffmpeg-synthesized material (a procedural Mandelbrot zoom,
; nobody's footage) encoded as a genuine AVI/MJPEG stream, for the same
; "no licensing question to ask of anyone" reason as the MPEG-1 clip.
section .rodata
align 16
global g_mjpegClipStart
global g_mjpegClipEnd
g_mjpegClipStart:
    incbin "kernel/mpeg/testclip_mjpeg.avi"
g_mjpegClipEnd:
