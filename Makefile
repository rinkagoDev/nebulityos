# NebulityOS bare-metal kernel build.
#
# No cross-compiler: we use the host gcc in freestanding mode instead,
# which is why the flags below are so defensive (no exceptions/RTTI/stack
# protector/PIC — anything that assumes a hosted runtime underneath us).
#
# True 64-bit (x86_64/long mode) now, not 32-bit protected mode: -m64
# targets the host's native 64-bit gcc, matched by nasm's elf64 object
# format and ld's elf_x86_64 output. GRUB/multiboot2 itself always starts
# any kernel in 32-bit protected mode first regardless of this - boot.asm
# is the one file that still contains real 32-bit instructions, to do the
# long-mode transition by hand before anything else runs (see its own
# comment) - but every other object in OBJS is genuinely compiled as
# 64-bit code from here on.
# -mno-red-zone: the red zone (128 bytes below rsp a leaf function can
# use without adjusting rsp) isn't safe once asynchronous interrupts can
# land on this same stack - an ISR firing mid-leaf-function would stomp
# it. -mgeneral-regs-only: refuses to emit any FPU/MMX/SSE instruction
# (and errors out if source code tries to use float/double) - kept on
# for every file except the three below, which now genuinely need real
# floating point (a ported JS engine - JS numbers are IEEE-754 doubles)
# and are compiled against kernel/fpu.hpp's FPU/SSE enablement instead.
# Everywhere else, this flag still means a stray compiler-generated SSE
# move (gcc likes using them for struct copies at -O2) is a compile
# error instead of a runtime #UD fault - exactly the guarantee it
# always gave, just no longer kernel-wide.
CXX := g++
CC := gcc
AS := nasm
LD := ld

CXXFLAGS := -std=c++17 -m64 -mno-red-zone -mgeneral-regs-only \
            -ffreestanding -fno-exceptions -fno-rtti \
            -fno-stack-protector -fno-pic -fno-pie \
            -Wall -Wextra -O2 -c -MMD -MP
ASFLAGS := -f elf64
LDFLAGS := -m elf_x86_64 -T linker.ld -nostdlib -z noexecstack

# Requested boot framebuffer resolution (see boot.asm's own comment on
# why this has to be a build-time choice, not a runtime setting) -
# `make RES=1440p` or `make RES=4k` for the two named shortcuts, or
# `make RES=WxH` for ANY width x height (e.g. `RES=640x480`,
# `RES=1366x768`, `RES=1680x1050`) - this is a genuine arbitrary parse,
# not a lookup table of a few blessed sizes, since the multiboot2
# framebuffer tag this feeds (boot.asm) takes a plain width/height/depth
# triple and GRUB/VBE negotiate whatever's actually available from
# there. Unrecognized/unset falls back to 1080p, a safe step up that
# fits comfortably in the 16 MiB of VRAM a default QEMU std-vga device
# has (4k at 32bpp alone needs ~32 MiB, more than that device has
# unless given -vga std -vram_size_mb 64 or similar - 4k is still
# offered here since real hardware/a bigger emulated card isn't this
# constrained, but it's the one mode worth testing with extra VRAM
# explicitly before trusting it).
RES ?= 1080p
ifeq ($(RES),4k)
  FB_WIDTH := 3840
  FB_HEIGHT := 2160
else ifeq ($(RES),1440p)
  FB_WIDTH := 2560
  FB_HEIGHT := 1440
else ifeq ($(RES),1080p)
  FB_WIDTH := 1920
  FB_HEIGHT := 1080
else ifneq (,$(findstring x,$(RES)))
  _RES_PARTS := $(subst x, ,$(RES))
  _RES_W := $(word 1,$(_RES_PARTS))
  _RES_H := $(word 2,$(_RES_PARTS))
  ifeq ($(and $(_RES_W),$(_RES_H)),)
    FB_WIDTH := 1920
    FB_HEIGHT := 1080
  else
    FB_WIDTH := $(_RES_W)
    FB_HEIGHT := $(_RES_H)
  endif
else
  FB_WIDTH := 1920
  FB_HEIGHT := 1080
endif

# The three floating-point-using translation units (see the comment
# above): same freestanding/no-redzone/no-stack-protector discipline as
# everything else, just without -mgeneral-regs-only. elk.c and
# jsshim.c are plain C (so they get $(CC)/$(CFLAGS), not g++), and
# elk.c's own #include <assert.h>/<math.h>/<stdio.h>/<stdlib.h>/
# <string.h> are redirected (via -I) to kernel/jsshim/'s own tiny
# freestanding stand-ins instead of the host's real libc headers -
# see that directory's own files for exactly what each one shims.
CXXFLAGS_FPU := -std=c++17 -m64 -mno-red-zone \
                -ffreestanding -fno-exceptions -fno-rtti \
                -fno-stack-protector -fno-pic -fno-pie \
                -Wall -Wextra -O2 -c -MMD -MP
CFLAGS_FPU := -std=c11 -m64 -mno-red-zone \
              -ffreestanding -fno-stack-protector -fno-pic -fno-pie \
              -Wall -Wextra -O2 -c -Ikernel/jsshim -MMD -MP

# DOOM (kernel/doom/*.c, vendored unmodified from doomgeneric - see
# kernel/doomshim.cpp's own file comment): same floating-point-enabled,
# freestanding/no-redzone discipline as the FPU files above, but with
# warnings off (-w) rather than -Wall -Wextra - this is someone else's
# ~90-file, 25-year-old C codebase we're not in the business of
# "fixing" warnings in, and its own #includes resolve against
# kernel/doomshim/'s stand-in headers (-Ikernel/doomshim) the same way
# elk.c's resolve against kernel/jsshim/'s.
CFLAGS_DOOM := -std=c11 -m64 -mno-red-zone \
               -ffreestanding -fno-stack-protector -fno-pic -fno-pie \
               -w -O2 -c -Ikernel/doomshim -Ikernel/doom -MMD -MP

OBJS := boot/boot.o \
        boot/gdt_flush.o \
        boot/isr_stubs.o \
        kernel/kernel.o \
        kernel/vga.o \
        kernel/framebuffer.o \
        kernel/serial.o \
        kernel/gdt.o \
        kernel/pic.o \
        kernel/idt.o \
        kernel/keyboard.o \
        kernel/libc.o \
        kernel/heap.o \
        kernel/shell.o \
        kernel/cxxabi_stubs.o \
        kernel/crt_init.o \
        kernel/klt.o \
        kernel/kana.o \
        kernel/quill.o \
        kernel/scribe.o \
        kernel/scf.o \
        kernel/timer.o \
        kernel/task.o \
        kernel/paging.o \
        boot/task_switch.o \
        boot/doomwad.o \
        boot/badapple.o \
        kernel/badappleapp.o \
        boot/mpegclip.o \
        kernel/mpegshim.o \
        kernel/mpegapp.o \
        boot/mjpegclip.o \
        boot/tlsroots.o \
        kernel/avimjpeg.o \
        kernel/mjpegapp.o \
        kernel/ata.o \
        kernel/ahci.o \
        kernel/uhci.o \
        kernel/usbstor.o \
        kernel/nebfs.o \
        kernel/parttable.o \
        kernel/rtc.o \
        kernel/mouse.o \
        kernel/astral.o \
        kernel/calc.o \
        kernel/notes.o \
        kernel/stopwatch.o \
        kernel/app.o \
        kernel/terminator.o \
        kernel/countdown.o \
        kernel/wintile.o \
        kernel/wmc.o \
        kernel/guitk.o \
        kernel/meminfo.o \
        kernel/elfload.o \
        kernel/user_test_blob.o \
        kernel/usermode.o \
        boot/usermode_switch.o \
        kernel/syscall.o \
        kernel/ar.o \
        kernel/tarfile.o \
        kernel/debpkg.o \
        kernel/deb_test_blob.o \
        kernel/acpi.o \
        kernel/pci.o \
        kernel/image.o \
        kernel/imgcodec.o \
        kernel/bootlog.o \
        kernel/modules.o \
        kernel/users.o \
        kernel/vfs.o \
        kernel/ac97.o \
        kernel/e1000.o \
        kernel/net.o \
        kernel/tls/tlse_amalgam.o \
        kernel/tlsshim.o \
        kernel/browser.o \
        kernel/fpu.o \
        kernel/elk.o \
        kernel/jsshim.o \
        kernel/jsrun.o \
        kernel/doomshim.o \
        kernel/doomapp.o \
        kernel/doom/am_map.o \
        kernel/doom/d_event.o \
        kernel/doom/d_items.o \
        kernel/doom/d_iwad.o \
        kernel/doom/d_loop.o \
        kernel/doom/d_main.o \
        kernel/doom/d_mode.o \
        kernel/doom/d_net.o \
        kernel/doom/doomdef.o \
        kernel/doom/doomgeneric.o \
        kernel/doom/doomstat.o \
        kernel/doom/dstrings.o \
        kernel/doom/dummy.o \
        kernel/doom/f_finale.o \
        kernel/doom/f_wipe.o \
        kernel/doom/g_game.o \
        kernel/doom/hu_lib.o \
        kernel/doom/hu_stuff.o \
        kernel/doom/i_cdmus.o \
        kernel/doom/i_endoom.o \
        kernel/doom/i_input.o \
        kernel/doom/i_joystick.o \
        kernel/doom/i_scale.o \
        kernel/doom/i_sound.o \
        kernel/doom/i_system.o \
        kernel/doom/i_timer.o \
        kernel/doom/i_video.o \
        kernel/doom/info.o \
        kernel/doom/m_argv.o \
        kernel/doom/m_bbox.o \
        kernel/doom/m_cheat.o \
        kernel/doom/m_config.o \
        kernel/doom/m_controls.o \
        kernel/doom/m_fixed.o \
        kernel/doom/m_menu.o \
        kernel/doom/m_misc.o \
        kernel/doom/m_random.o \
        kernel/doom/memio.o \
        kernel/doom/p_ceilng.o \
        kernel/doom/p_doors.o \
        kernel/doom/p_enemy.o \
        kernel/doom/p_floor.o \
        kernel/doom/p_inter.o \
        kernel/doom/p_lights.o \
        kernel/doom/p_map.o \
        kernel/doom/p_maputl.o \
        kernel/doom/p_mobj.o \
        kernel/doom/p_plats.o \
        kernel/doom/p_pspr.o \
        kernel/doom/p_saveg.o \
        kernel/doom/p_setup.o \
        kernel/doom/p_sight.o \
        kernel/doom/p_spec.o \
        kernel/doom/p_switch.o \
        kernel/doom/p_telept.o \
        kernel/doom/p_tick.o \
        kernel/doom/p_user.o \
        kernel/doom/r_bsp.o \
        kernel/doom/r_data.o \
        kernel/doom/r_draw.o \
        kernel/doom/r_main.o \
        kernel/doom/r_plane.o \
        kernel/doom/r_segs.o \
        kernel/doom/r_sky.o \
        kernel/doom/r_things.o \
        kernel/doom/s_sound.o \
        kernel/doom/sha1.o \
        kernel/doom/sounds.o \
        kernel/doom/st_lib.o \
        kernel/doom/st_stuff.o \
        kernel/doom/statdump.o \
        kernel/doom/tables.o \
        kernel/doom/v_video.o \
        kernel/doom/w_checksum.o \
        kernel/doom/w_file.o \
        kernel/doom/w_file_stdc.o \
        kernel/doom/w_main.o \
        kernel/doom/w_wad.o \
        kernel/doom/wi_stuff.o \
        kernel/doom/z_zone.o

all: nebulityos.iso

kernel.bin: $(OBJS) linker.ld
	$(LD) $(LDFLAGS) -o kernel.bin $(OBJS)

%.o: %.asm
	$(AS) $(ASFLAGS) $< -o $@

# Explicit rule (ahead of the generic %.o: %.asm pattern above, which
# GNU make prefers in exactly this situation) so boot.asm's multiboot2
# framebuffer tag gets this build's requested resolution - see RES/
# FB_WIDTH/FB_HEIGHT above and boot.asm's own comment.
boot/boot.o: boot/boot.asm
	$(AS) $(ASFLAGS) -DFB_WIDTH=$(FB_WIDTH) -DFB_HEIGHT=$(FB_HEIGHT) $< -o $@

boot/doomwad.o: boot/doomwad.asm kernel/doomwad/freedoom1.wad
	$(AS) $(ASFLAGS) $< -o $@

boot/badapple.o: boot/badapple.asm kernel/badapple/badapple_frames.bin
	$(AS) $(ASFLAGS) $< -o $@

boot/mpegclip.o: boot/mpegclip.asm kernel/mpeg/testclip.mpg
	$(AS) $(ASFLAGS) $< -o $@

boot/tlsroots.o: boot/tlsroots.asm kernel/tls/cacert.pem
	$(AS) $(ASFLAGS) $< -o $@

# kernel/mpegshim.cpp directly text-includes the vendored pl_mpeg.h
# implementation (see that file's own #define PL_MPEG_IMPLEMENTATION) -
# same "don't police someone else's code's warnings" treatment DOOM's
# C sources get (-w), floating-point enabled like every other real-
# float translation unit (-Ikernel/mpegshim redirects its <string.h>/
# <stdlib.h> the same way -Ikernel/jsshim does for elk.c).
kernel/mpegshim.o: kernel/mpegshim.cpp kernel/mpeg/pl_mpeg.h
	$(CXX) -std=c++17 -m64 -mno-red-zone -ffreestanding -fno-exceptions -fno-rtti \
	       -fno-stack-protector -fno-pic -fno-pie -w -O2 -c -Ikernel/mpegshim $< -o $@

kernel/mpegapp.o: kernel/mpegapp.cpp
	$(CXX) $(CXXFLAGS_FPU) $< -o $@

boot/mjpegclip.o: boot/mjpegclip.asm kernel/mpeg/testclip_mjpeg.avi
	$(AS) $(ASFLAGS) $< -o $@

# Both of these do a little double-precision division (a framerate from
# a microseconds-per-frame header field) - same FPU-enabled treatment
# as mpegapp.cpp/mpegshim.cpp above, not the kernel-wide default.
kernel/avimjpeg.o: kernel/avimjpeg.cpp
	$(CXX) $(CXXFLAGS_FPU) $< -o $@

kernel/mjpegapp.o: kernel/mjpegapp.cpp
	$(CXX) $(CXXFLAGS_FPU) $< -o $@

# kernel/tls/{tlse.c,libtomcrypt.c} (TLS 1.0-1.3 + crypto, Unlicense -
# see kernel/tls/SOURCE.md), vendored unmodified, pulled in by the
# thin kernel/tls/tlse_amalgam.c driver and compiled as plain C (not
# C++ - see that file's own comment for why: implicit void* conversions
# that are valid C but not C++). No FPU flags needed - confirmed no
# float/double usage anywhere in either vendored file. -Ikernel/tlsshim
# redirects its #include <...> the same way -Ikernel/jsshim does for
# elk.c. kernel/tlsshim.cpp is the C++ half of the same shim layer (see
# that file's own comment) - also needs -Ikernel/tlsshim, since it
# redirects <time.h>/<sys/time.h> the same way.
kernel/tls/tlse_amalgam.o: kernel/tls/tlse_amalgam.c kernel/tls/tlse.c kernel/tls/libtomcrypt.c kernel/tls/tlse.h
	$(CC) -std=c11 -m64 -mno-red-zone -ffreestanding -fno-stack-protector \
	      -fno-pic -fno-pie -w -O2 -c -Ikernel/tlsshim -MMD -MP $< -o $@

kernel/tlsshim.o: kernel/tlsshim.cpp kernel/tlsapi.hpp kernel/tls/tlse.h
	$(CXX) -std=c++17 -m64 -mno-red-zone -ffreestanding -fno-exceptions -fno-rtti \
	       -fno-stack-protector -fno-pic -fno-pie -w -O2 -c -Ikernel/tlsshim -MMD -MP $< -o $@

kernel/jsrun.o: kernel/jsrun.cpp
	$(CXX) $(CXXFLAGS_FPU) $< -o $@

kernel/elk.o: kernel/elk.c
	$(CC) $(CFLAGS_FPU) $< -o $@

kernel/jsshim.o: kernel/jsshim.c
	$(CC) $(CFLAGS_FPU) $< -o $@

kernel/doomshim.o: kernel/doomshim.cpp
	$(CXX) $(CXXFLAGS_FPU) $< -o $@

kernel/doomapp.o: kernel/doomapp.cpp
	$(CXX) $(CXXFLAGS_FPU) -Ikernel/doomshim -Ikernel/doom $< -o $@

kernel/doom/%.o: kernel/doom/%.c
	$(CC) $(CFLAGS_DOOM) $< -o $@

%.o: %.cpp
	$(CXX) $(CXXFLAGS) $< -o $@

nebulityos.iso: kernel.bin grub.cfg
	cp kernel.bin isodir/boot/kernel.bin
	cp grub.cfg isodir/boot/grub/grub.cfg
	grub-mkrescue -o nebulityos.iso isodir 2>/dev/null

clean:
	rm -f $(OBJS) $(OBJS:.o=.d) kernel.bin nebulityos.iso

.PHONY: all clean

# Auto-generated header dependencies (one .d per .o, written by -MMD -MP
# above): without this, editing a shared header like commandtree.hpp or
# interrupts.hpp left every .cpp that includes it looking up-to-date to
# make, so `make` silently relinked stale .o files instead of
# recompiling them - exactly the kind of invisible bug this project
# can't afford given there's no git history to bisect against. The
# leading '-' means a missing/not-yet-built .d (first build, or after
# `make clean`) is silently ignored rather than a hard error.
-include $(OBJS:.o=.d)
