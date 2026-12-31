#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
"""Make the images for an ATmega328P with the boot loader rx_f801_boot
(Python 3, stdlib only).

    avr_image.py update FIRMWARE.elf OUT.hex
    avr_image.py combined FIRMWARE.elf LOADER.elf OUT.hex
    avr_image.py loader LOADER.elf OUT.hex

update    the program alone, as the loader takes it over the serial line
combined  the program and the loader, for a programmer (tools/avr_isp.py)
loader    the loader alone, for a programmer; it then waits for an update

The loader accepts only a program that says how long it is, and whose checksum
is right. "update" and "combined" put both where the vector of the interrupt
SPM_READY is, which must not be in use. "combined" also has the mark at 0x7780
that the loader itself writes after an update: the program is complete.
See rx_f801_boot/portable/boot.ads.

Exit status: 0 done, 1 this cannot be made.
"""
import argparse
import os
import struct
import sys

FLASH_SIZE = 32 * 1024
LOADER_START = 0x7800
PAGE = 128
MARK_START = LOADER_START - PAGE
COMPLETE = b"Ada ok\r\n"          # Boot.Mark
COUNT_AT = 0x64                 # vector 25, SPM_READY
VECTORS = 26
AVR = 83                        # e_machine


class Unfit(Exception):
    pass


def crc16(data, value=0xFFFF):
    """Polynomial 0x1021, highest bit first."""
    for byte in data:
        value ^= byte << 8
        for _ in range(8):
            value = (value << 1 ^ (0x1021 if value & 0x8000 else 0)) & 0xFFFF
    return value


def read_elf(path):
    """{address: byte} of what goes into the flash."""
    try:
        with open(path, "rb") as f:
            raw = f.read()
    except OSError as e:
        raise Unfit("cannot read %s: %s" % (path, e.strerror))
    if raw[:6] != b"\x7fELF\x01\x01" or \
            struct.unpack_from("<H", raw, 18)[0] != AVR:
        raise Unfit(path + " is no ELF file for an AVR")
    segments, sections = struct.unpack_from("<2I", raw, 28)
    size, count, step, number = struct.unpack_from("<4H", raw, 42)
    loaded = [struct.unpack_from("<5I", raw, segments + k * size)
              for k in range(count)]
    data = {}
    # By sections, since the linker also counts the file's own headers as
    # something to load. Where a section goes to, its segment says: that of
    # the variables' first values begins at another address in the RAM.
    for k in range(number):
        kind, flags, _, offset, length = struct.unpack_from(
            "<5I", raw, sections + k * step + 4)
        if kind == 8 or not flags & 2 or not length:      # nothing to load
            continue
        for what, start, _, address, size_in_file in loaded:
            if what == 1 and start <= offset < start + size_in_file:
                address += offset - start
                break
        else:
            raise Unfit(path + ": a section is in no segment")
        if address >= 0x800000:                           # EEPROM, fuses
            continue
        if address + length > FLASH_SIZE:
            raise Unfit(path + " does not fit into the flash")
        for i, byte in enumerate(raw[offset:offset + length]):
            data[address + i] = byte
    if not data:
        raise Unfit(path + " has nothing for the flash")
    return data


def pages(data, first):
    """From first on, whole pages, with FF where nothing is."""
    count = (max(data) - first) // PAGE + 1
    return bytes(data.get(first + k, 0xFF) for k in range(count * PAGE))


def crc16_before(data, value):
    """crc16 backwards: from which value do these data lead to this one?"""
    for byte in reversed(data):
        for _ in range(8):
            value = (value ^ 0x1021) >> 1 | 0x8000 if value & 1 else value >> 1
        value ^= byte << 8
    return value


def seal(program):
    """Put in the number of pages, and the two bytes that make the checksum
    0. A step of it begins with XOR, so what the two bytes have to be is what
    the checksum is before them, XOR what it would have to be for zeros."""
    image = bytearray(program)
    at = COUNT_AT + 2
    image[COUNT_AT:at] = [len(image) // PAGE, 0]
    wanted = crc16_before(b"\0\0" + image[at + 2:], 0)
    image[at:at + 2] = (crc16(image[:at]) ^ wanted).to_bytes(2, "big")
    assert crc16(image) == 0
    return bytes(image)


def is_sealed(image):
    """Would the loader take this program? image: the flash from 0 on."""
    count = image[COUNT_AT] if len(image) > COUNT_AT else 0
    return (0 < count <= MARK_START // PAGE
            and count * PAGE <= len(image)
            and crc16(image[:count * PAGE]) == 0)


def load_program(path):
    data = read_elf(path)
    if max(data) >= MARK_START:
        raise Unfit("%s ends at 0x%04X, but the boot loader needs the flash "
                    "from 0x%04X on" % (path, max(data), MARK_START))
    program = pages(data, 0)
    vectors = [program[4 * k:4 * k + 4] for k in range(VECTORS)]
    if any(v[:2] != b"\x0c\x94" for v in vectors):
        raise Unfit(path + " does not begin with 26 vectors, each a JMP")
    # What an unused one looks like: the C library's all go to one place.
    if vectors.count(vectors[COUNT_AT // 4]) < VECTORS // 2:
        raise Unfit(path + " uses the interrupt SPM_READY, but length and "
                           "checksum for the boot loader have to go there")
    return seal(program)


def load_loader(path):
    data = read_elf(path)
    if min(data) != LOADER_START:
        raise Unfit("%s begins at 0x%04X and not at 0x%04X"
                    % (path, min(data), LOADER_START))
    return pages(data, LOADER_START)


def write_hex(path, parts):
    lines = []
    for first, data in parts:
        for at in range(0, len(data), 16):
            part = data[at:at + 16]
            lines.append(bytes([len(part), first + at >> 8, first + at & 255,
                                0]) + part)
    lines.append(b"\0\0\0\1")
    with open(path, "w") as f:
        for line in lines:
            f.write(":%s%02X\n" % (line.hex().upper(), -sum(line) & 255))
    print("%s: %s" % (os.path.relpath(path), ", ".join(
        "0x%04X to 0x%04X" % (first, first + len(data) - 1)
        for first, data in parts)))


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    commands = parser.add_subparsers(dest="command", required=True)
    for name, inputs in (("update", ["firmware"]),
                         ("combined", ["firmware", "loader"]),
                         ("loader", ["loader"])):
        p = commands.add_parser(name)
        for i in inputs + ["out"]:
            p.add_argument(i)
    options = parser.parse_args()
    try:
        parts = []
        if options.command != "loader":
            parts.append((0, load_program(options.firmware)))
        if options.command != "update":
            parts.append((LOADER_START, load_loader(options.loader)))
        if options.command == "combined":
            parts.insert(1, (MARK_START, COMPLETE.ljust(PAGE, b"\xff")))
        write_hex(options.out, parts)
        return 0
    except (Unfit, OSError) as e:
        print("avr_image: %s" % e, file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
