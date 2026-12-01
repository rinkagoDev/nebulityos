#!/usr/bin/env python3
"""NebulityOS — nimg_convert.py

Converts any real image (PNG/JPEG/BMP/whatever Pillow reads) into
NIMG1, a tiny custom raw image format invented for this kernel because
there's no PNG/JPEG decoder in a freestanding, from-scratch OS and
writing one from scratch is far too large a lift just to put a picture
behind the desktop icons. NIMG1 is deliberately as simple as a format
gets - no compression, no color palette, no chunks - so the kernel-side
loader (see kernel/image.hpp/.cpp) can be a few dozen lines instead of
a real image library:

  offset 0: 5 bytes   magic "NIMG1"
  offset 5: 2 bytes   width,  little-endian u16
  offset 7: 2 bytes   height, little-endian u16
  offset 9: w*h*3 bytes  RGB888 pixel data, row-major, top-to-bottom,
                         red-green-blue per pixel, no padding between
                         rows (unlike a BMP, which pads rows to 4 bytes)

That's it - no transparency, no frames, nothing. Honest trade for a
kernel that still only writes bytes into a linear framebuffer one pixel
at a time (see framebuffer.hpp's own file comment).

Resizes/letterboxes (preserves aspect ratio, pads with black bars
rather than distorting the picture) to the target resolution, which
defaults to 640x360 — chosen specifically to fit NebFS's current 1 MiB
per-file cap: 640*360*3 = 691,200 bytes, comfortably under the 1,048,576
byte (1 MiB) slot size with the 9-byte header added back in. The kernel
scale-blits this up (nearest-neighbor, the only kind of scaling a
from-scratch framebuffer blitter can cheaply do - see image.hpp) to
whatever the real screen resolution turns out to be, so one modest,
disk-cheap image still fills a much bigger display.

Usage:
    python3 nimg_convert.py photo.jpg wallpaper.nimg
    python3 nimg_convert.py photo.jpg wallpaper.nimg --width 800 --height 450

Then inject the .nimg file onto a NebFS image the same way any other
file goes on, with the existing nebfs_inject.py:
    python3 nebfs_inject.py disk.img wallpaper.nimg wallpaper.nimg
"""
import argparse
import struct
import sys

try:
    from PIL import Image
except ImportError:
    sys.exit("error: this tool needs Pillow (pip install Pillow --break-system-packages)")

MAGIC = b"NIMG1"


def letterbox(img, target_w, target_h):
    """Resizes img to fit inside target_w x target_h, preserving aspect
    ratio, and pads the leftover space with black bars - same idea as a
    widescreen movie letterboxed onto a 4:3 TV. Never distorts/stretches
    the picture, which a plain .resize(w, h) would do for any image
    whose aspect ratio doesn't already match the target exactly."""
    src_w, src_h = img.size
    scale = min(target_w / src_w, target_h / src_h)
    new_w = max(1, round(src_w * scale))
    new_h = max(1, round(src_h * scale))
    resized = img.resize((new_w, new_h), Image.LANCZOS)

    canvas = Image.new("RGB", (target_w, target_h), (0, 0, 0))
    paste_x = (target_w - new_w) // 2
    paste_y = (target_h - new_h) // 2
    canvas.paste(resized, (paste_x, paste_y))
    return canvas


def convert(src_path, dst_path, width, height):
    if width > 0xFFFF or height > 0xFFFF:
        sys.exit("error: width/height must each fit in 16 bits")

    img = Image.open(src_path).convert("RGB")
    img = letterbox(img, width, height)

    pixel_bytes = img.tobytes("raw", "RGB")
    expected = width * height * 3
    if len(pixel_bytes) != expected:
        sys.exit(f"internal error: got {len(pixel_bytes)} pixel bytes, expected {expected}")

    total_size = 9 + len(pixel_bytes)
    max_file_size = 2048 * 512  # NebFS's current 1 MiB/file cap (see nebfs.hpp)
    if total_size > max_file_size:
        sys.exit(f"error: {width}x{height} RGB888 is {total_size} bytes with the header - "
                  f"over NebFS's {max_file_size} byte ({max_file_size // 1024} KiB) per-file cap. "
                  f"Pick a smaller --width/--height.")

    with open(dst_path, "wb") as f:
        f.write(MAGIC)
        f.write(struct.pack("<HH", width, height))
        f.write(pixel_bytes)

    print(f"wrote {dst_path}: {width}x{height} NIMG1, {total_size} bytes "
          f"({max_file_size - total_size} bytes of headroom under the 1 MiB cap)")
    print("inject it onto a NebFS image with:")
    print(f"  python3 nebfs_inject.py <disk.img> {dst_path} wallpaper.nimg")
    print("then boot with that image attached and turn on the wallpaper in SETTINGS.")


def main():
    p = argparse.ArgumentParser(description="Convert a real image into NIMG1 for NebulityOS's wallpaper support.")
    p.add_argument("source", help="any image Pillow can open (PNG, JPEG, BMP, ...)")
    p.add_argument("dest", help="output .nimg path")
    p.add_argument("--width", type=int, default=640, help="target width (default 640)")
    p.add_argument("--height", type=int, default=360, help="target height (default 360)")
    args = p.parse_args()
    convert(args.source, args.dest, args.width, args.height)


if __name__ == "__main__":
    main()
