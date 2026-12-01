; NebulityOS - embeds a real trusted root CA bundle directly into the
; kernel binary, the same incbin-past-NebFS's-size-cap pattern
; boot/doomwad.asm/boot/badapple.asm/boot/mpegclip.asm already use for
; their own oversized payloads.
;
; kernel/tls/cacert.pem is Mozilla's trusted-root CA bundle (the exact
; same set curl/most browsers ship), mirrored via the certifi project
; on GitHub - see kernel/tls/SOURCE.md for where it came from and its
; license (public domain / "do whatever you want", per Mozilla's own
; terms for this data). kernel/tlsshim.cpp hands this straight to
; tlse's own tls_load_root_certificates() at TLS-context creation time,
; so net.https/the Browser app can do a REAL certificate-chain
; validation against REAL trusted roots - not just "accept anything"
; (see tlsapi.hpp's file comment for what's still honestly not covered:
; no revocation checking (OCSP/CRL), no pinning).

section .rodata
align 16

global g_tlsRootsStart
global g_tlsRootsEnd

g_tlsRootsStart:
    incbin "kernel/tls/cacert.pem"
g_tlsRootsEnd:
