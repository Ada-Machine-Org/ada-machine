#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
"""Self-test for avr_image.py, on ELF files made here."""
import os
import random
import struct
import subprocess
import sys
import tempfile

import avr_image
from avr_isp import read_hex

TOOL = os.path.join(os.path.dirname(os.path.abspath(__file__)), "avr_image.py")
failures = 0


def check(name, ok, detail=""):
    global failures
    print(("PASS  " if ok else "FAIL  ") + "avr_image.py: " + name
          + (": " + str(detail) if detail and not ok else ""))
    if not ok:
        failures += 1


def elf(name, parts, machine=83):
    """parts: address in the flash, address when it runs, contents. As lld
    does it, the headers are in a segment too, one page before the first."""
    segments = [(1, 0, 0x7000, 0x7000, 52, 52, 4, 1)]
    sections = [(0,) * 10]
    body, at = b"", 0x400
    for load, run, data in parts:
        segments.append((1, at + len(body), run, load, len(data), len(data),
                         5, 1))
        sections.append((0, 1, 6, run, at + len(body), len(data), 0, 0, 1, 0))
        body += data
    # Neither goes to the flash: variables, and a section for a debugger.
    segments.append((1, at + len(body), 0x800100, 0x800100, 0, 64, 6, 1))
    sections.append((0, 8, 3, 0x800100, at + len(body), 64, 0, 0, 1, 0))
    sections.append((0, 1, 0, 0, 0, 52, 0, 0, 1, 0))
    table = 52 + 32 * len(segments)
    raw = b"\x7fELF\x01\x01\x01".ljust(16, b"\0") + struct.pack(
        "<HHIIIIIHHHHHH", 2, machine, 1, 0, 52, table, 0, 52, 32,
        len(segments), 40, len(sections), 0)
    raw += b"".join(struct.pack("<8I", *s) for s in segments)
    raw += b"".join(struct.pack("<10I", *s) for s in sections)
    path = os.path.join(folder, name)
    with open(path, "wb") as f:
        f.write(raw.ljust(at, b"\0") + body)
    return path


def run(*arguments):
    out = os.path.join(folder, "out.hex")
    if os.path.exists(out):
        os.remove(out)
    p = subprocess.run([sys.executable, TOOL, *arguments, out],
                       capture_output=True, text=True)
    return p, read_hex(out) if os.path.exists(out) else None


def refused(name, text, *arguments):
    p, data = run(*arguments)
    check(name, p.returncode == 1 and text in p.stderr and data is None
          and "Traceback" not in p.stderr, p.stderr)


with tempfile.TemporaryDirectory() as folder:
    rnd = random.Random(801)

    def rubbish(count):
        return bytes(rnd.randrange(256) for _ in range(count))

    check("checksum", avr_image.crc16(b"123456789") == 0x29B1)

    vectors = bytearray(b"\x0c\x94\x40\x00" * 26)
    vectors[2], vectors[14] = 0x34, 0x99                # reset, one in use
    code = bytes(vectors) + rubbish(1000)
    first_values = rubbish(20)
    parts = [(0, 0, code), (len(code), 0x800200, first_values)]
    program = elf("program", parts)
    loader_code = b"\x11\x24" + rubbish(1933)
    loader = elf("loader", [(0x7800, 0x7800, loader_code)])

    whole = bytearray((code + first_values).ljust(9 * 128, b"\xff"))
    p, data = run("update", program)
    image = bytes(data[a] for a in range(len(data)))
    whole[0x64:0x68] = image[0x64:0x68]
    check("update", p.returncode == 0 and image == bytes(whole), p.stderr)
    check("its length and checksum", image[0x64:0x66] == b"\x09\x00"
          and avr_image.crc16(image) == 0 and avr_image.is_sealed(image))
    check("one wrong bit", not any(
        avr_image.is_sealed(image[:k] + bytes([image[k] ^ 1 << k % 8])
                            + image[k + 1:]) for k in range(len(image))))
    check("without them", not avr_image.is_sealed(
        (code + first_values).ljust(9 * 128, b"\xff")))
    good = 0
    for pages in (1, 2, 3, 50, 238, 239):
        good += avr_image.is_sealed(avr_image.seal(
            b"\x0c\x94" + rubbish(pages * 128 - 2)))
    check("all lengths", good == 6)

    p, both = run("combined", program, loader)
    check("combined", p.returncode == 0
          and bytes(both[a] for a in range(len(image))) == image
          and bytes(both[0x7800 + k] for k in range(2048))
          == loader_code.ljust(2048, b"\xff")
          and bytes(both[0x7780 + k] for k in range(128))
          == b"Ada ok\r\n".ljust(128, b"\xff")
          and len(both) == len(image) + 128 + 2048, p.stderr)
    p, alone = run("loader", loader)
    check("loader alone", p.returncode == 0 and min(alone) == 0x7800
          and all(both[a] == alone[a] for a in alone), p.stderr)

    refused("no loader", "begins at 0x0000", "combined", program, program)
    refused("loader as program", "from 0x7780 on", "update", loader)
    refused("program too long", "from 0x7780 on", "update",
            elf("long", [(0, 0, code + b"\0" * (0x7781 - len(code)))]))
    p, _ = run("update", elf("full", [(0, 0, code.ljust(0x7780, b"\1"))]))
    check("the longest program", p.returncode == 0, p.stderr)
    vectors[0x66] = 0x77
    refused("SPM_READY in use", "SPM_READY", "update",
            elf("spm", [(0, 0, bytes(vectors) + code[104:])]))
    refused("no vectors", "26 vectors", "update",
            elf("none", [(0, 0, rubbish(500))]))
    refused("not for an AVR", "no ELF file for an AVR", "update",
            elf("arm", parts, machine=40))
    refused("no ELF file", "no ELF file for an AVR", "update", TOOL)
    refused("no file", "cannot read", "update", os.path.join(folder, "x"))

print("test_avr_image: " + ("FAILED" if failures else "all checks passed"))
sys.exit(1 if failures else 0)
