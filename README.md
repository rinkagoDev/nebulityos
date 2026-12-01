# NebulityOS
NebulityOS is a freestanding x86-64 hobby operating system written in C++17, featuring a custom kernel, memory management, multitasking, filesystem, hardware drivers, networking stack, graphical desktop environment, scripting language and native applications.

**A bare-metal x86-64 operating system written from scratch in C++17.**

NebulityOS is a hobby and educational operating system built around a freestanding C++17 kernel, running in true x86-64 long mode. It boots through GRUB2 using Multiboot2, with a custom NASM boot stub responsible for the initial transition into the kernel, followed by GDT, IDT and PIC initialization.

The goal was to build an actual operating system rather than just a kernel that can print text to a screen. Over time, the project grew to include memory management, process isolation, multitasking, storage, networking, graphics, a desktop environment and a growing collection of applications.

## Under the hood

Memory management is handled through real memory-map detection, a dynamically growing heap and per-process page tables for memory isolation. NebulityOS also supports preemptive multitasking through PIT timer interrupts, Ring 3 user mode, a syscall ABI and a minimal ELF64 loader for executing userspace programs.

Storage is handled by NebFS, a custom filesystem with a block allocator and no fixed filesystem size caps. A virtual filesystem layer provides a common interface for multiple storage devices, including legacy ATA/IDE using PIO, AHCI/SATA using DMA and USB mass storage through UHCI and SCSI Bulk-Only Transport. MBR and GPT partition tables can also be parsed.

## Graphics and user environment

The graphical side of NebulityOS is powered by a linear framebuffer negotiated through Multiboot2, with build-time resolution options ranging from 640x480 up to 4K.

Running on top of it is Astral, a pixel-native tiling window manager and desktop environment. It provides a dock, taskbar, application launcher, desktop icons, notifications and a dedicated settings interface. For situations where a graphical environment is unnecessary, there is also a classic VGA-text-style terminal mode.

## Networking and communication

Networking is implemented around a real Intel e1000 PCI network driver and a custom protocol stack covering IPv4, ARP, ICMP, UDP and TCP. DHCP is supported for network configuration, while BearSSL provides TLS and HTTPS functionality with actual certificate and hostname validation. Hardware entropy from RDRAND and RDSEED is used for cryptographic randomness.

## The command environment

NebulityOS uses StructureScript as its command language. It supports two ways of interacting with the same command tree: a structured dotted syntax and a traditional flag-based syntax. The system also includes a multi-pane tiling terminal with job control.

User management is handled through individual accounts and SHA-256 password hashing. Input is provided by custom PS/2 keyboard and mouse drivers, including US, Turkish-Q and JIS keyboard layouts, Japanese hiragana and katakana romaji input, and IntelliMouse scroll wheel support.

## Applications

The system comes with its own collection of built-in applications, including Quill and Scribe text editors, a calculator, notes, stopwatch and countdown tools, a file manager, process and system monitors, and a browser with CSS and JavaScript capabilities.

There is also an image codec, a DOOM port and an MPEG-1 video player. For software outside the built-in application collection, NebulityOS provides a third-party application SDK that allows external flat binaries to execute on the system.

## Development

NebulityOS is an ongoing project. Its components are developed and integrated individually, with a focus on implementing actual system functionality rather than relying on placeholder interfaces or simulated subsystems.

There is still plenty to work on, plenty to debug and probably a few things that will break along the way. That's part of building an operating system from the ground up.

**NebulityOS v0.1**

---

# Credits

NebulityOS is a hobby/educational freestanding kernel, and large parts of it are genuinely original (the pixel compositor, window manager, network stack, filesystem, shell, JPEG/PNG decoder, and so on). Where it leans on someone else's work instead of reinventing it, that work is vendored as close to unmodified as this kernel's no-libc environment allows, and credited here. In-OS, this same list is available via the `credits` command (or Apps > Credits in Astral).

#### Fonts

**Red Hat Mono** (Red Hat, SIL Open Font License 1.1) - the system's one and only text font (`kernel/font8x16.inc`), rasterized at build time from the Regular/Bold/Italic/Bold-Italic weights into an 8x16 antialiased grayscale bitmap.

#### DOOM

**Freedoom** (`kernel/doomwad/freedoom1.wad`, BSD-3-Clause - see `kernel/doomwad/FREEDOOM-LICENSE.txt`) - the free IWAD this kernel's DOOM port ships and plays, since id Software's original data files aren't freely redistributable.

**doomgeneric** / Chocolate Doom lineage (GPL-2, id Software and the Chocolate Doom/doomgeneric contributors) - the DOOM source port itself (`kernel/doom/*`), ported to this kernel's own video/input/sound/file backends via `kernel/doomshim.cpp`.

#### Bad Apple!!

The shadow-art animation data this kernel's Bad Apple app plays back (`kernel/badapple/badapple_frames.bin`) was repacked from the [cawibo/bad-apple](https://github.com/cawibo/bad-apple) data repack - see `kernel/badapple/SOURCE.md` for exactly how. The underlying animation is by あにら; the song is by Alstroemeria Records.

#### MPEG-1 video / MP2 audio

**pl_mpeg** by Dominic Szablewski (MIT - see `kernel/mpeg/SOURCE.md`) - a real MPEG-1 + MP2 decoder, behind the MPEG app (`kernel/mpegapp.cpp`) and its `kernel/mpegshim.cpp` bridge. The MPEG app's test clip is an original ffmpeg-synthesized pattern, not real-world footage.

#### Motion JPEG

No third-party codec - the AVI/RIFF container parsing (`kernel/avimjpeg.cpp`) is NebulityOS's own hand-written code, and the actual pixels are decoded by this kernel's own from-scratch JPEG decoder (`kernel/imgcodec.cpp`). Credited here anyway since its test clip, like the MPEG app's, is an original ffmpeg-synthesized pattern - see `kernel/mpeg/SOURCE.md`.

#### TLS / HTTPS

**tlse** by Eduard Suica (Unlicense) and the **LibTomCrypt** amalgamation by Tom St Denis (public domain) - a real TLS 1.0-1.3 client with real AES/ChaCha20-Poly1305 record encryption, built on a from-scratch bignum and crypto library. TLS sessions now get a real hardware RNG (RDSEED/RDRAND, CPU permitting) and real certificate chain/hostname validation against an embedded, real trusted root CA bundle (**cacert.pem**, Mozilla's root store, mirrored via the [certifi](https://github.com/certifi/python-certifi) project). See `kernel/tls/SOURCE.md` for the full picture, including this kernel's own shim layer (`kernel/tlsshim.cpp`, `kernel/tls/tlse_amalgam.c`, `kernel/tlsapi.hpp`) and the one honest, stated limitation that remains: on a CPU with neither RDSEED nor RDRAND, entropy falls back to a non-cryptographic PRNG.

LibTomCrypt's real SHA-256 also backs real, salted password hashing for `users::` accounts now (`kernel/sha256.hpp`, a thin wrapper around the same vendored `sha256_init`/`_process`/`_done` TLS already relies on) - see `kernel/users.hpp` for the stored format and its own honest limitations (no bcrypt/scrypt/Argon2-style work factor).

#### Desktop icons

**Font Awesome Free 6** (Fonticons, Inc.) - the solid-style SVG icon set, licensed [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). One icon per built-in Astral app was rasterized ahead of time (host-side, `rsvg-convert` + Pillow - not run by the kernel) into a small 32x32 8-bit coverage mask, baked straight into the binary as `kernel/icon_glyphs.hpp` and blitted with `fb::blitAlphaMask()` - the same technique this kernel's own font renderer already uses for glyphs, just applied to real icon art instead of letterforms. No SVG parsing or image decoding happens at runtime; see that file's own header comment for the full pipeline and the app-name-to-icon mapping.
