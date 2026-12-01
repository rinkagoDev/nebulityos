/* NebulityOS third-party app linker script.
 *
 * Places app_main at the very start of the image, at the exact address
 * kernel/app.hpp's kLoadAddress copies the flat binary to and jumps to
 * (0x900000) - these two addresses must agree, by hand, since there's
 * no shared build between an app and the kernel. If you ever change one,
 * change the other.
 *
 * ENTRY(app_main) tells the linker which symbol to record as the entry
 * point, but what actually matters for a flat binary is physical
 * placement, not the ELF entry field (the loader doesn't read it) - the
 * `*(.text.app_main) *(.text)` ordering below is what guarantees
 * app_main's machine code is the very first thing at address 0x900000,
 * which is what makes "jump to kLoadAddress" reach it.
 */

ENTRY(app_main)

SECTIONS
{
    . = 0x900000;

    .text : {
        *(.text.app_main)
        *(.text)
    }

    .rodata : {
        *(.rodata)
    }

    .data : {
        *(.data)
    }

    .bss : {
        *(COMMON)
        *(.bss)
    }

    /DISCARD/ : {
        *(.comment)
        *(.eh_frame)
        *(.note.*)
    }
}
