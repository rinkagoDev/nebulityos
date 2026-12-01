#!/usr/bin/env python3
"""NebulityOS — nebfs_inject.py

Writes a compiled flat binary (see sdk/neb_app.h and sdk/app.ld) directly
onto a NebFS-formatted disk image, from the host, with no running kernel
involved. This is the "install" half of apps.run: build your app, inject
it with this tool, then boot NebulityOS with that disk image attached and
run it with `apps.run <name>`.

This replicates NebFS v2's on-disk format exactly as kernel/nebfs.cpp
reads and writes it — reverse-engineered from that source, not invented
here. v2 replaced v1's fixed 16-file/1MiB-slot table with a real bitmap
block allocator (see nebfs.hpp's file comment for the honest limitations
that still exist - contiguous-only allocation, so fragmentation is a real
possibility on a disk that's been written to a lot):

  sector 0 (512 bytes): superblock
    offset 0:  8 bytes   magic "NEBFS002"
    offset 16: 4 bytes   total sectors at format time, little-endian u32
    offset 20: 4 bytes   file-table capacity (256)
    offset 24: 4 bytes   file-table start sector
    offset 28: 4 bytes   file-table sector count (32)
    offset 32: 4 bytes   bitmap start sector
    offset 36: 4 bytes   bitmap sector count
    offset 40: 4 bytes   data start sector
    offset 44: 4 bytes   data block count (1 block = 1 sector)

  file table: 256 entries x 64 bytes each (8 per 512-byte sector, 32
  sectors total), starting at the superblock's own "file-table start"
    offset 0:  24 bytes  name (NUL-padded, not NUL-terminated if full)
    offset 24: 1 byte    used flag (0/1)
    offset 25: 3 bytes   padding (zero)
    offset 28: 4 bytes   file size in bytes, little-endian u32
    offset 32: 4 bytes   starting data block (relative to data start), u32
    offset 36: 4 bytes   allocated block count, u32
    offset 40: 24 bytes  reserved (zero)

  bitmap: one bit per data block (1 = allocated, 0 = free), starting at
  the superblock's own "bitmap start", sized in sectors per the
  superblock's own "bitmap sector count" - NOT a fixed constant, since
  it depends on how big the drive was when it got formatted.

  data: starts at the superblock's own "data start". A file's blocks are
  always one CONTIGUOUS run - no multi-extent chains - sized to exactly
  what it needs (rounded up to a whole 512-byte block), not a fixed slot.
  A write only touches as many sectors as the file actually needs, same
  as v1 and same as the kernel driver's writeFile().

If the target image doesn't exist yet, this tool creates it pre-
formatted (so you can boot straight from a fresh image with no manual
`drive.mount` step first — though mounting an unformatted blank image
also works, the kernel formats it itself the first time). An existing
image that's already NebFS v2 has its REAL on-disk layout (table/bitmap/
data locations and sizes) read back from its own superblock rather than
assumed, since those depend on how big the drive was at format time, not
on a fixed constant this tool could just hard-code.
"""
import argparse
import os
import struct
import sys

SECTOR_SIZE = 512
MAGIC = b"NEBFS002"

MAX_FILES = 256
ENTRY_BYTES = 64
ENTRIES_PER_SECTOR = SECTOR_SIZE // ENTRY_BYTES  # 8
TABLE_SECTORS = MAX_FILES // ENTRIES_PER_SECTOR  # 32

TABLE_START = 1  # sector 0 is the superblock

# A brand new image this tool creates gets this many sectors - 32 MiB,
# the same fallback the kernel itself falls back to if a real drive's
# IDENTIFY DEVICE ever answers with 0 (see ata::driveSectorCount() /
# nebfs.cpp's kFallbackSectors). Only matters for a FRESH image: an
# existing one keeps whatever size (and superblock-recorded layout) it
# already has.
DEFAULT_TOTAL_SECTORS = 65536


def read_sector(f, n):
    f.seek(n * SECTOR_SIZE)
    data = f.read(SECTOR_SIZE)
    if len(data) < SECTOR_SIZE:
        data += b"\x00" * (SECTOR_SIZE - len(data))
    return data


def write_sector(f, n, data):
    assert len(data) == SECTOR_SIZE
    f.seek(n * SECTOR_SIZE)
    f.write(data)


def compute_layout(total_sectors):
    """Mirrors Volume::formatFresh()'s layout math exactly."""
    after_table = TABLE_START + TABLE_SECTORS
    remaining_estimate = max(0, total_sectors - after_table)
    bitmap_sectors = remaining_estimate // 8 // 512 + 1
    bitmap_start = after_table
    data_start = bitmap_start + bitmap_sectors
    data_blocks = max(0, total_sectors - data_start)
    return {
        "total_sectors": total_sectors,
        "table_start": TABLE_START,
        "table_sectors": TABLE_SECTORS,
        "bitmap_start": bitmap_start,
        "bitmap_sectors": bitmap_sectors,
        "data_start": data_start,
        "data_blocks": data_blocks,
    }


def write_superblock(f, layout):
    sb = bytearray(SECTOR_SIZE)
    sb[0:8] = MAGIC
    struct.pack_into("<I", sb, 16, layout["total_sectors"])
    struct.pack_into("<I", sb, 20, MAX_FILES)
    struct.pack_into("<I", sb, 24, layout["table_start"])
    struct.pack_into("<I", sb, 28, layout["table_sectors"])
    struct.pack_into("<I", sb, 32, layout["bitmap_start"])
    struct.pack_into("<I", sb, 36, layout["bitmap_sectors"])
    struct.pack_into("<I", sb, 40, layout["data_start"])
    struct.pack_into("<I", sb, 44, layout["data_blocks"])
    write_sector(f, 0, bytes(sb))


def read_layout(f):
    sb = read_sector(f, 0)
    return {
        "total_sectors": struct.unpack_from("<I", sb, 16)[0],
        "table_start": struct.unpack_from("<I", sb, 24)[0],
        "table_sectors": struct.unpack_from("<I", sb, 28)[0],
        "bitmap_start": struct.unpack_from("<I", sb, 32)[0],
        "bitmap_sectors": struct.unpack_from("<I", sb, 36)[0],
        "data_start": struct.unpack_from("<I", sb, 40)[0],
        "data_blocks": struct.unpack_from("<I", sb, 44)[0],
    }


def read_table(f, layout):
    entries = []
    for sec in range(layout["table_sectors"]):
        raw = read_sector(f, layout["table_start"] + sec)
        for j in range(ENTRIES_PER_SECTOR):
            base = j * ENTRY_BYTES
            name = raw[base:base + 24]
            used = raw[base + 24]
            size = struct.unpack_from("<I", raw, base + 28)[0]
            start_block = struct.unpack_from("<I", raw, base + 32)[0]
            block_count = struct.unpack_from("<I", raw, base + 36)[0]
            entries.append({"name": name, "used": used, "size": size,
                             "start_block": start_block, "block_count": block_count})
    return entries


def write_table(f, layout, entries):
    for sec in range(layout["table_sectors"]):
        raw = bytearray(SECTOR_SIZE)
        for j in range(ENTRIES_PER_SECTOR):
            e = entries[sec * ENTRIES_PER_SECTOR + j]
            base = j * ENTRY_BYTES
            name = e["name"][:24].ljust(24, b"\x00")
            raw[base:base + 24] = name
            raw[base + 24] = 1 if e["used"] else 0
            struct.pack_into("<I", raw, base + 28, e["size"])
            struct.pack_into("<I", raw, base + 32, e["start_block"])
            struct.pack_into("<I", raw, base + 36, e["block_count"])
        write_sector(f, layout["table_start"] + sec, bytes(raw))


def read_bitmap(f, layout):
    raw = bytearray()
    for sec in range(layout["bitmap_sectors"]):
        raw += read_sector(f, layout["bitmap_start"] + sec)
    return raw


def write_bitmap(f, layout, bitmap):
    for sec in range(layout["bitmap_sectors"]):
        chunk = bytes(bitmap[sec * SECTOR_SIZE:(sec + 1) * SECTOR_SIZE])
        write_sector(f, layout["bitmap_start"] + sec, chunk)


def bit_test(bitmap, block):
    byte_idx = block // 8
    bit = 1 << (block % 8)
    if byte_idx >= len(bitmap):
        return True
    return (bitmap[byte_idx] & bit) != 0


def bit_set(bitmap, block, value):
    byte_idx = block // 8
    bit = 1 << (block % 8)
    if byte_idx >= len(bitmap):
        return
    if value:
        bitmap[byte_idx] |= bit
    else:
        bitmap[byte_idx] &= ~bit & 0xFF


def mark_range(bitmap, start_block, count, value):
    for i in range(count):
        bit_set(bitmap, start_block + i, value)


def find_free_run(bitmap, data_blocks, blocks_needed):
    if blocks_needed == 0:
        return 0
    run_start = 0
    run_len = 0
    for i in range(data_blocks):
        if not bit_test(bitmap, i):
            if run_len == 0:
                run_start = i
            run_len += 1
            if run_len >= blocks_needed:
                return run_start
        else:
            run_len = 0
    return None


def format_fresh(f, total_sectors):
    layout = compute_layout(total_sectors)
    write_superblock(f, layout)
    entries = [{"name": b"", "used": 0, "size": 0, "start_block": 0, "block_count": 0}
               for _ in range(MAX_FILES)]
    write_table(f, layout, entries)
    bitmap = bytearray(layout["bitmap_sectors"] * SECTOR_SIZE)
    write_bitmap(f, layout, bitmap)
    return layout


def ensure_image(path):
    is_new = not os.path.exists(path)
    mode = "r+b" if not is_new else "w+b"
    f = open(path, mode)
    if is_new:
        f.truncate(DEFAULT_TOTAL_SECTORS * SECTOR_SIZE)
        layout = format_fresh(f, DEFAULT_TOTAL_SECTORS)
        print(f"created a fresh {DEFAULT_TOTAL_SECTORS * SECTOR_SIZE} byte NebFS v2 image at {path} "
              f"({layout['data_blocks']} data blocks, {MAX_FILES} file slots)")
    else:
        header = read_sector(f, 0)
        if header[0:8] != MAGIC:
            print(f"{path} doesn't look like a NebFS v2 image (bad magic, or an old v1 image) "
                  f"- formatting it fresh")
            cur_sectors = os.path.getsize(path) // SECTOR_SIZE
            total = cur_sectors if cur_sectors >= DEFAULT_TOTAL_SECTORS else DEFAULT_TOTAL_SECTORS
            if cur_sectors < total:
                f.truncate(total * SECTOR_SIZE)
            format_fresh(f, total)
    return f


def inject(image_path, file_path, name):
    with open(file_path, "rb") as src:
        data = src.read()

    if len(data) == 0:
        sys.exit(f"error: {file_path} is empty")

    name_bytes = name.encode("ascii")
    if len(name_bytes) > 23:
        sys.exit(f"error: name '{name}' is longer than NebFS's 23-char limit")

    f = ensure_image(image_path)
    try:
        layout = read_layout(f)
        entries = read_table(f, layout)
        bitmap = read_bitmap(f, layout)

        sectors_needed = (len(data) + SECTOR_SIZE - 1) // SECTOR_SIZE
        if sectors_needed > layout["data_blocks"]:
            sys.exit(f"error: {file_path} is {len(data)} bytes - bigger than this image's whole "
                      f"data region ({layout['data_blocks'] * SECTOR_SIZE} bytes)")

        slot = None
        for i, e in enumerate(entries):
            if e["used"] and e["name"].rstrip(b"\x00") == name_bytes:
                slot = i
                break

        if slot is not None and sectors_needed <= entries[slot]["block_count"]:
            # Fits in the run this file already has - reuse it, same as
            # the kernel driver's writeFile() does.
            start_block = entries[slot]["start_block"]
            new_block_count = entries[slot]["block_count"]
        else:
            if slot is not None:
                mark_range(bitmap, entries[slot]["start_block"], entries[slot]["block_count"], False)
            else:
                for i, e in enumerate(entries):
                    if not e["used"]:
                        slot = i
                        break
                if slot is None:
                    sys.exit(f"error: no free slot on this NebFS image (all {MAX_FILES} files used)")
            found = find_free_run(bitmap, layout["data_blocks"], sectors_needed)
            if found is None:
                sys.exit(f"error: not enough contiguous free space on {image_path} for "
                          f"{sectors_needed} blocks (fragmented, or genuinely out of room)")
            start_block = found
            new_block_count = sectors_needed
            mark_range(bitmap, start_block, sectors_needed, True)

        base_sector = layout["data_start"] + start_block
        remaining = data
        for b in range(sectors_needed):
            chunk = remaining[:SECTOR_SIZE]
            remaining = remaining[SECTOR_SIZE:]
            sector = chunk.ljust(SECTOR_SIZE, b"\x00")
            write_sector(f, base_sector + b, sector)

        entries[slot]["name"] = name_bytes
        entries[slot]["used"] = 1
        entries[slot]["size"] = len(data)
        entries[slot]["start_block"] = start_block
        entries[slot]["block_count"] = new_block_count
        write_table(f, layout, entries)
        write_bitmap(f, layout, bitmap)
        print(f"injected {file_path} ({len(data)} bytes) as '{name}' into slot {slot} of {image_path}")
        print(f"boot with that image attached, then: drive.mount  ->  apps.run {name}")
    finally:
        f.close()


def main():
    p = argparse.ArgumentParser(description="Inject a flat binary onto a NebFS v2 disk image.")
    p.add_argument("image", help="path to the disk image (created fresh if it doesn't exist)")
    p.add_argument("file", help="path to the flat binary to inject (e.g. hello.flat)")
    p.add_argument("name", help="the name to save it under on the drive (apps.run uses this)")
    args = p.parse_args()
    inject(args.image, args.file, args.name)


if __name__ == "__main__":
    main()
