/* NebulityOS kernel linker script.
 * Loads the kernel at the conventional 1MiB mark — safely above the BIOS/
 * real-mode area and below the typical memory hole, and where GRUB's
 * multiboot2 loader expects a higher-half-less kernel to live. Still true
 * now that the kernel is genuinely 64-bit code: there's no higher-half
 * split yet (see boot.asm's identity-map comment), so linking low, same
 * as the 32-bit build did, is still the right call - gcc's default
 * ("small") code model already assumes everything lives in the low 2GiB,
 * which this satisfies with room to spare. */

OUTPUT_FORMAT(elf64-x86-64)
OUTPUT_ARCH(i386:x86-64)
ENTRY(_start)

SECTIONS
{
    . = 1M;

    .multiboot_header : {
        *(.multiboot_header)
    }

    .text : {
        *(.text)
    }

    .rodata : {
        *(.rodata)
    }

    .data : {
        *(.data)
    }

    /* Global C++ constructors (e.g. the shell's static CommandTree). With
     * -nostdlib there's no crt0 to run these for us — kernel_main calls
     * them itself at startup by walking this array (see crt_init.cpp). */
    .init_array : {
        PROVIDE_HIDDEN(__init_array_start = .);
        KEEP(*(SORT_BY_INIT_PRIORITY(.init_array.*)))
        KEEP(*(.init_array))
        PROVIDE_HIDDEN(__init_array_end = .);
    }

    .bss : {
        *(COMMON)
        *(.bss)
    }

    /* Where the kernel's own image (code, data, bss - everything the
     * linker placed) ends in physical memory. meminfo.cpp reads this to
     * know where it's safe to start handing out real RAM from the
     * multiboot2 memory map for the heap - anything below this address
     * is the kernel itself (or the boot-time page tables/stack, which
     * live in its .bss), not free memory, however the memory map labels
     * it. */
    _kernel_end = .;
}
