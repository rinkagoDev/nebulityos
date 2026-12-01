// NebulityOS third-party app SDK - neb_app.h
//
// This is the whole SDK: one header describing the ABI the kernel hands
// your app, plus app.ld (the linker script that places your code where
// the kernel's loader expects it) and the build recipe below. There's no
// shared build system between your app and the kernel - this header is
// a hand-maintained mirror of kernel/app.hpp's AppApi struct, so if you
// see this comment out of sync with a running kernel, trust the kernel
// source, not this file.
//
// WHAT THIS IS NOT: a general-purpose app platform, and specifically
// NOT Linux binary compatibility - the loader can read a plain ELF32
// executable's headers (see below), but there's no int 0x80/syscall
// instruction handling, no dynamic linker, and no libc, so an actual
// Linux binary still won't run here. What you get instead: no
// relocations, no dynamic memory beyond what you bring yourself, no
// protection from the kernel (you ARE the kernel's address space while
// you're running), and only one app runs at a time, synchronously,
// blocking the tile that launched it - same model as Quill or Astral.
// An honest v1, not a pretend-complete one.
//
// --- Writing an app ---------------------------------------------------
//
// Your app is a single C or C++ function:
//
//     extern "C" NEB_APP_ENTRY void app_main(AppApi* api) {
//         api->print("Hello from a NebulityOS app!\n");
//     }
//
// It must be called exactly `app_main`, extern "C" (no C++ name
// mangling), and marked NEB_APP_ENTRY - the loader jumps to byte 0 of
// your binary, and app.ld places whatever lands in the .text.app_main
// section first, so NEB_APP_ENTRY (which just puts app_main in that
// section) is what actually guarantees it ends up at the front rather
// than wherever the compiler happened to emit it. You get one argument:
// a pointer to the AppApi vtable below, already filled in by the
// kernel. Everything you do - printing, reading keys, yielding, timing
// - goes through it.
//
// --- Building it -------------------------------------------------------
//
// Same cross-compile flags the kernel itself uses (host gcc as its own
// cross-compiler, since this is a 32-bit freestanding target):
//
//   g++ -std=c++17 -m32 -ffreestanding -fno-exceptions -fno-rtti \
//       -fno-stack-protector -fno-pic -fno-pie -O2 -c hello.cpp -o hello.o
//   ld -m elf_i386 -T app.ld -nostdlib -o hello.elf hello.o
//
// At this point hello.elf is already runnable: the kernel's loader
// (kernel/app.cpp) checks for the ELF magic bytes, and if it finds
// them, reads e_entry and the program headers and loads each PT_LOAD
// segment to its p_vaddr - no paging on this kernel means p_vaddr IS a
// physical address, so that's all loading an ELF here takes. Inject
// hello.elf directly (see tools/nebfs_inject.py) and run it with
// `apps.run hello`.
//
// If you'd rather not ship ELF headers at all, the older route still
// works too - strip it down to a raw flat binary and the loader falls
// back to treating byte 0 of the file as byte 0 of the load address:
//
//   objcopy -O binary hello.elf hello.flat
//
// Either hello.elf or hello.flat works with apps.run; the loader tells
// them apart by checking for the ELF magic bytes at the start of the
// file.
#pragma once

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct AppApi {
    uint32_t abiVersion;             // must match NEB_APP_ABI_VERSION below
    void (*print)(const char* text);
    void (*printDec)(unsigned int value);
    void (*newline)(void);
    int (*hasChar)(void);            // nonzero if a key is waiting
    char (*popChar)(void);           // only meaningful after hasChar()
    void (*yield)(void);             // cooperative yield - call this in any loop
    unsigned int (*ticks)(void);     // PIT ticks since boot, 100/sec
} AppApi;

#define NEB_APP_ABI_VERSION 1u

// Put this between extern "C" and your app_main definition's return
// type (see the example above) - app.ld places the .text.app_main
// section first in the image, and this is what puts app_main there.
// Without it, app_main's position in the compiled output is at the
// compiler's discretion, not guaranteed to be first - which matters
// for the flat-binary build (objcopy below) and is harmless either way
// for the ELF build, since that one is found by e_entry instead.
#define NEB_APP_ENTRY __attribute__((section(".text.app_main")))

#ifdef __cplusplus
}
#endif
