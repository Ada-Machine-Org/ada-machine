#!/usr/bin/env python3
"""Makes the flash image of a program for a chip of Espressif.

    esp_image.py --chip esp32c3 [--flash-size 4MB] [--flash-mode dio]
                 [--flash-freq 40m] [--fill] PROGRAM.elf IMAGE.bin

The image goes to the chip's boot offset (it is printed). It has two parts:

1. What the boot ROM loads into RAM: a header, the segments of the ELF file that
   have an address in RAM, a checksum and a SHA-256.
2. Segments with an address in a flash window, without any header, at the offset
   that belongs to the address: page n of a window is page n of the flash. The
   program maps these pages itself. Part 1 has to end before them.

--fill makes the file as large as the flash, as simulators want it.

The header is that of ESP-IDF, components/bootloader_support/include/
esp_app_format.h (esp_image_header_t).
"""
import argparse
import hashlib
import struct
import sys

#  id       of esp_app_format.h (esp_chip_id_t)
#  boot     where the ROM looks for the image
#  ram      [first, last + 1) of addresses the ROM can load to
#  windows  [first, last + 1) of flash seen through the cache; first is page 0
CHIPS = {
    'esp32c3': {
        'id': 5, 'boot': 0,
        'ram': [(0x3FC80000, 0x3FCE0000), (0x4037C000, 0x403E0000)],
        'windows': [(0x42000000, 0x42800000), (0x3C000000, 0x3C800000)],
        'freq': {'80m': 0xF, '40m': 0, '26m': 1, '20m': 2},
    },
}
MODES = {'qio': 0, 'qout': 1, 'dio': 2, 'dout': 3}
SIZES = {'1MB': 0, '2MB': 1, '4MB': 2, '8MB': 3, '16MB': 4}
PAGE = 0x10000
MAX_SEGMENTS = 16


def load_segments(path):
    """-> (entry, [(address, bytes)]) of a 32-bit little-endian ELF file. The
    sections count and not the program headers: the linker may put a gap without
    contents and the section behind it into one segment."""
    data = open(path, 'rb').read()
    if data[:6] != b'\x7fELF\x01\x01':
        sys.exit(f'{path}: not a 32-bit little-endian ELF file')
    entry, _, shoff = struct.unpack_from('<III', data, 24)
    size, count = struct.unpack_from('<HH', data, 46)
    NOBITS, ALLOC = 8, 2
    parts = []
    for n in range(count):
        _, kind, flags, address, offset, length = struct.unpack_from('<6I', data, shoff + n * size)
        if kind != NOBITS and flags & ALLOC and length:
            parts.append((address, data[offset:offset + length]))
    result = []
    for address, contents in sorted(parts):
        if result:
            first, before = result[-1]
            gap = address - first - len(before)
            if gap < 0:
                sys.exit(f'{path}: two sections at {address:#x}')
            if gap < 16:        # alignment
                result[-1] = first, before + bytes(gap) + contents
                continue
        result.append((address, contents))
    return entry, result


def inside(address, length, ranges):
    return any(first <= address and address + length <= last for first, last in ranges)


def rom_part(chip, entry, segments, mode, size_freq):
    """The header, the segments for RAM, checksum and hash"""
    if not 0 < len(segments) <= MAX_SEGMENTS:
        sys.exit(f'{len(segments)} segments for RAM; the boot ROM takes 1 to {MAX_SEGMENTS}')
    out = struct.pack('<BBBBI', 0xE9, len(segments), mode, size_freq, entry)
    #  WP pin: none; default drive strength; any revision of the chip; with hash
    out += struct.pack('<B3xHBHH4xB', 0xEE, chip['id'], 0, 0, 0xFFFF, 1)
    checksum = 0xEF
    for address, data in segments:
        if address % 4:
            sys.exit(f'segment at {address:#x} does not start at a word')
        data += bytes(-len(data) % 4)
        out += struct.pack('<II', address, len(data)) + data
        for word in struct.unpack(f'<{len(data) // 4}I', data):
            checksum ^= word
    #  The checksum is that of bytes
    checksum ^= checksum >> 16
    checksum = (checksum ^ checksum >> 8) & 0xFF
    out += bytes(-(len(out) + 1) % 16) + bytes([checksum])
    return out + hashlib.sha256(out).digest()


def build(chip, elf, mode='dio', freq='40m', size='4MB', fill=False):
    """-> the image, to be written at the boot offset of the chip"""
    entry, segments = load_segments(elf)
    ram, flash = [], []
    for address, data in segments:
        for first, last in chip['windows']:
            if first <= address and address + len(data) <= last:
                flash.append((address - first, data))
                break
        else:
            if not inside(address, len(data), chip['ram']):
                sys.exit(f'{elf}: segment at {address:#x} is neither in RAM nor in a flash window')
            ram.append((address, data))
    if not inside(entry, 4, [(a, a + len(d)) for a, d in ram]):
        sys.exit(f'{elf}: the entry point {entry:#x} is not in a segment for RAM')

    limit = int(size[:-2]) << 20
    image = rom_part(chip, entry, ram, MODES[mode], SIZES[size] << 4 | chip['freq'][freq])
    end = chip['boot'] + len(image)
    for offset, data in sorted(flash):
        if offset < end:
            sys.exit(f'{elf}: the part for RAM ends at {end:#x} of the flash and overlaps the '
                     f'part that starts at {offset:#x}')
        image += b'\xff' * (offset - end) + data
        end = offset + len(data)
    if end > limit:
        sys.exit(f'{elf}: {end} bytes do not fit into {size}')
    if fill:
        image = b'\xff' * chip['boot'] + image + b'\xff' * (limit - end)
    return image


def main():
    p = argparse.ArgumentParser(description=__doc__,
                                formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument('--chip', required=True, choices=sorted(CHIPS))
    p.add_argument('--flash-size', default='4MB', choices=sorted(SIZES))
    p.add_argument('--flash-mode', default='dio', choices=sorted(MODES))
    p.add_argument('--flash-freq', default='40m')
    p.add_argument('--fill', action='store_true')
    p.add_argument('elf')
    p.add_argument('image')
    args = p.parse_args()
    chip = CHIPS[args.chip]
    if args.flash_freq not in chip['freq']:
        p.error(f'--flash-freq: one of {", ".join(chip["freq"])}')
    image = build(chip, args.elf, args.flash_mode, args.flash_freq, args.flash_size, args.fill)
    with open(args.image, 'wb') as f:
        f.write(image)
    print(f'{args.image}: {len(image)} bytes for flash offset {0 if args.fill else chip["boot"]:#x}')


if __name__ == '__main__':
    main()
