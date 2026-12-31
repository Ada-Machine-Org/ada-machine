#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
"""Read and write an ATmega328P through the programmer of spike 7 (Python 3,
stdlib only, macOS and Linux).

    avr_isp.py --port PORT identify
    avr_isp.py --port PORT read [--flash FILE] [--eeprom FILE]
    avr_isp.py --port PORT write IMAGE.hex --erase [--with-boot-loader]
    avr_isp.py check IMAGE.hex [--with-boot-loader]

identify  shows signature, fuses and lock bits. Changes nothing.
read      copies flash and EEPROM into binary files. Changes nothing.
write     erases the chip, writes the image, reads it back and compares.
check     looks at the image only, without a programmer.

--with-boot-loader  the image has a boot loader at 0x7800, with a program or
          without. Written only if the fuses make the chip start there.

Fuses and lock bits are never written; the programmer refuses that too.

Exit status: 0 done (after write: written and compared), 1 did not work, 2
wrong call or unfit image, and nothing was touched.
"""
import argparse
import os
import select
import sys
import termios
import time

import avr_image

FLASH_SIZE = 32 * 1024
LOADER_START = avr_image.LOADER_START
MARK_START = avr_image.MARK_START
EEPROM_SIZE = 1024
PAGE = 128
BLOCK = 128                     # read at once
CHIPS = {b"\x1e\x95\x0f": "ATmega328P", b"\x1e\x95\x14": "ATmega328"}
FIRMWARE_MARK = 0x37            # parameter 0xA0, AVR_ISP.STK500

# AVR_ISP.Outcome
OUTCOMES = [
    "no error",
    "the chip is not in programming mode: the programmer has been restarted, "
    "or waited for more than 5 seconds",
    "RESET stays low: a short circuit, or no supply",
    "no answer from the chip: look at the wires, at its supply and its clock",
    "the chip does not answer any more, or not as before: look at the wires",
    "the chip does not finish erasing or writing",
    "the chip is no ATmega328P, so it may only be read",
    "the chip has not been erased in this session",
    "this page has been written already since the chip was erased",
    "the lock bits are still set after erasing",
    "the programmer's SPI reports an error",
    "the programmer refuses that on principle"]


class Failure(Exception):
    """Did not work: exit status 1."""


class Unfit(Exception):
    """Wrong call or unfit image: exit status 2."""


# ---- The programmer --------------------------------------------------------

class Programmer:
    """STK500 version 1, as far as spike 7 speaks it."""

    def __init__(self, path):
        self.fd = None
        try:
            self.fd = os.open(path, os.O_RDWR | os.O_NOCTTY | os.O_NONBLOCK)
            mode = termios.tcgetattr(self.fd)
            mode[0] = termios.IGNBRK                              # input
            mode[1] = 0                                           # output
            # Without HUPCL, so that closing the port does not restart the
            # board.
            mode[2] = termios.CS8 | termios.CREAD | termios.CLOCAL
            mode[3] = 0
            mode[4] = mode[5] = termios.B115200
            mode[6][termios.VMIN] = mode[6][termios.VTIME] = 0
            termios.tcsetattr(self.fd, termios.TCSANOW, mode)
        except (OSError, termios.error) as e:
            self.close()
            raise Failure("cannot open the port %s: %s" % (path, e.args[-1]))

    def close(self):
        if self.fd is not None:
            os.close(self.fd)
            self.fd = None

    def _receive(self, count, seconds):
        """Up to count bytes; fewer if they do not come in time."""
        data, end = b"", time.monotonic() + seconds
        try:
            while len(data) < count:
                left = end - time.monotonic()
                if left <= 0 or not select.select([self.fd], [], [], left)[0]:
                    break
                part = os.read(self.fd, count - len(data))
                if not part:
                    raise Failure("the port is gone")
                data += part
        except OSError as e:
            raise Failure("the port is gone: %s" % e.strerror)
        return data

    def _send(self, data):
        end = time.monotonic() + 5
        try:
            while data:
                left = end - time.monotonic()
                if left <= 0 or not select.select([], [self.fd], [], left)[1]:
                    raise Failure("the port does not take any data")
                data = data[os.write(self.fd, data):]
        except OSError as e:
            raise Failure("the port is gone: %s" % e.strerror)

    def _is_quiet(self, seconds=0.05, limit=1.0):
        """Drop what comes until nothing has come for a while."""
        end = time.monotonic() + limit
        while time.monotonic() < end:
            if not self._receive(4096, seconds):
                return True
        return False

    def synchronise(self, seconds=6.0):
        """Opening the port can restart the ESP8266, and its boot loader then
        writes a text at another baud rate. An answer counts only if
        nothing follows it for a while."""
        end = time.monotonic() + seconds
        while time.monotonic() < end:
            if not self._is_quiet():
                continue
            self._send(b"\x30\x20")
            if self._receive(3, 0.25) == b"\x14\x10":
                return
        raise Failure("the programmer does not answer. Is this its port, and "
                      "is the image of spike 7 on it?")

    def command(self, data, count=0, seconds=5.0):
        """Send a command; return the count bytes of its answer and whether
        it was carried out."""
        self._send(bytes(data) + b"\x20")
        answer = self._receive(count + 2, seconds)
        if len(answer) < count + 2 or answer[0] != 0x14 \
                or answer[-1] not in (0x10, 0x11, 0x13):
            raise Failure("wrong or no answer from the programmer. If it was "
                          "restarted: a loose USB plug, or its supply is weak")
        return answer[1:-1], answer[-1] == 0x10

    def demand(self, data, count=0):
        answer, good = self.command(data, count)
        if not good:
            raise Failure(self.reason())
        return answer

    def reason(self):
        number = self.command([0x41, 0xA1], 1)[0][0]
        return OUTCOMES[number] if number < len(OUTCOMES) \
            else "unknown reason %d" % number

    def check_firmware(self):
        """Only our firmware keeps the rules that this tool relies on. A boot
        loader or another programmer may answer to the same commands."""
        mark, good = self.command([0x41, 0xA0], 1)
        if not good or mark[0] != FIRMWARE_MARK:
            raise Failure("something answers, but it is not the programmer of "
                          "spike 7. Nothing was sent to a chip")

    def enter(self):
        self.demand([0x50])

    def leave(self):
        self.command([0x51])

    def erase(self):
        self.demand([0x52])

    def parameter(self, number):
        return self.demand([0x41, number], 1)[0]

    def signature(self):
        return self.demand([0x75], 3)

    def read_byte(self, *instruction):
        return self.demand([0x56, *instruction], 1)[0]

    def fuses(self):
        return Fuses(low=self.read_byte(0x50, 0, 0, 0),
                     high=self.read_byte(0x58, 8, 0, 0),
                     extended=self.read_byte(0x50, 8, 0, 0),
                     lock=self.read_byte(0x58, 0, 0, 0))

    def _address(self, number):
        self.demand([0x55, number & 255, number >> 8])

    def read_flash(self, first, count):
        self._address(first // 2)
        return self.demand([0x74, count >> 8, count & 255, ord("F")], count)

    def read_eeprom(self, first, count):
        self._address(first)
        return self.demand([0x74, count >> 8, count & 255, ord("E")], count)

    def write_page(self, first, data):
        self._address(first // 2)
        self.demand(bytes([0x64, len(data) >> 8, len(data) & 255, ord("F")])
                    + data)


# ---- Fuses and lock bits ---------------------------------------------------

class Fuses:
    """As in the data sheet: a bit that is 0 is programmed."""

    def __init__(self, low, high, extended, lock):
        self.low, self.high = low, high
        self.extended, self.lock = extended, lock

    # Low fuse
    @property
    def is_divided_by_8(self):
        return not self.low & 0x80

    @property
    def is_clock_on_pb0(self):
        return not self.low & 0x40

    @property
    def is_crystal_of_16_mhz(self):
        return self.low & 15 in (6, 7, 14, 15)

    def clock(self):
        source = self.low & 15
        if source >= 8:
            return "crystal, low power, " + (
                "0.4 to 0.9 MHz", "0.9 to 3 MHz", "3 to 8 MHz",
                "8 to 16 MHz")[(source >> 1) - 4]
        return {0: "external clock signal at XTAL1", 1: "reserved value",
                2: "internal oscillator, 8 MHz",
                3: "internal oscillator, 128 kHz",
                4: "crystal, 32 kHz", 5: "crystal, 32 kHz",
                6: "crystal, full swing, up to 20 MHz",
                7: "crystal, full swing, up to 20 MHz"}[source]

    # High fuse
    @property
    def is_reset_disabled(self):
        return not self.high & 0x80

    @property
    def is_debug_wire_on(self):
        return not self.high & 0x40

    @property
    def is_spi_programming_on(self):
        return not self.high & 0x20

    @property
    def is_watchdog_always_on(self):
        return not self.high & 0x10

    @property
    def is_eeprom_kept(self):
        return not self.high & 0x08

    @property
    def boot_section(self):
        """Its first byte."""
        return FLASH_SIZE - (4096 >> (self.high >> 1 & 3))

    @property
    def starts_in_boot_section(self):
        return not self.high & 0x01

    # Extended fuse
    @property
    def brown_out(self):
        return {7: "off", 6: "1.8 V", 5: "2.7 V",
                4: "4.3 V"}.get(self.extended & 7, "reserved value")

    # Lock bits
    @property
    def is_read_protected(self):
        return self.lock & 3 not in (2, 3)

    def lock_meaning(self):
        text = {3: "flash and EEPROM can be read and written",
                2: "no writing before an erase; reading works",
                0: "no writing before an erase, and what is read is not the "
                   "contents"}.get(self.lock & 3, "undefined value; what is "
                                                  "read may be wrong")
        if self.lock & 0x3C != 0x3C:
            text += "; boot loader and program are protected from each other"
        return text

    def describe(self):
        def yes(value):
            return "yes" if value else "no"
        return [
            "Low fuse       %02X" % self.low,
            "  clock                      " + self.clock(),
            "  divided by 8               " + yes(self.is_divided_by_8),
            "  clock output at PB0        " + yes(self.is_clock_on_pb0),
            "High fuse      %02X" % self.high,
            "  starts                     "
            + ("in the boot section" if self.starts_in_boot_section
               else "at address 0"),
            "  boot section               from 0x%04X, %d bytes"
            % (self.boot_section, FLASH_SIZE - self.boot_section),
            "  RESET pin disabled         " + yes(self.is_reset_disabled),
            "  debugWIRE                  " + yes(self.is_debug_wire_on),
            "  programming by SPI         "
            + yes(self.is_spi_programming_on),
            "  watchdog always on         " + yes(self.is_watchdog_always_on),
            "  erasing keeps the EEPROM   " + yes(self.is_eeprom_kept),
            "Extended fuse  %02X" % self.extended,
            "  brown-out detector         " + self.brown_out,
            "Lock bits      %02X" % self.lock,
            "  " + self.lock_meaning()]

    def misfits(self):
        """What does not fit spike 5 on the RX-F801: 16 MHz crystal, 3.3 V,
        channel 2 at PB0, a watchdog that the program sets itself."""
        found = []
        if not self.is_crystal_of_16_mhz:
            found.append("the clock is not the 16 MHz crystal (%s): all times "
                         "would be wrong, or the chip would not run"
                         % self.clock())
        if self.is_divided_by_8:
            found.append("the clock is divided by 8: all times would be wrong")
        if self.is_watchdog_always_on:
            found.append("the watchdog is always on, from 16 ms after every "
                         "start: the program was not made for that")
        if self.brown_out == "4.3 V":
            found.append("the brown-out detector holds the chip in reset "
                         "below 4.3 V, so at 3.3 V it never starts")
        if self.is_clock_on_pb0:
            found.append("the clock comes out at PB0, which is channel 2")
        return found


def show_misfits(fuses):
    found = fuses.misfits()
    if found:
        print("These fuses do NOT fit spike 5 on the RX-F801:")
        for text in found:
            print("  - " + text)
        print("Neither this tool nor the programmer can change fuses.")
    else:
        print("These fuses fit spike 5 on the RX-F801.")


def read_boot_section(programmer, fuses):
    """None if it cannot be read."""
    if fuses.is_read_protected:
        return None
    return b"".join(programmer.read_flash(at, BLOCK) for at in
                    range(fuses.boot_section, FLASH_SIZE, BLOCK))


def is_empty(data):
    return data.count(255) == len(data)


def show_start(fuses, boot_section):
    """Where the chip starts, and what is there now."""
    if not fuses.starts_in_boot_section:
        return
    print("The chip starts at 0x%04X, in the boot section." %
          fuses.boot_section, end=" ")
    if boot_section is None:
        print("What is there cannot be read:\nthe lock bits protect it.")
    elif not is_empty(boot_section):
        print("There is a boot loader,\nor something else, now.")
    else:
        show_empty_boot_section(fuses)


def show_empty_boot_section(fuses):
    # An empty word, FFFF, acts as SBRS R31,7: go on with the next word, or
    # with the one after it, always the same, since nothing changes R31. The
    # boot section starts at an even word, and an even number of words lies
    # before the end of the flash. So both ways lead to exactly the end, and
    # from there to address 0. Each takes one clock per word.
    print("It is empty: the processor\nruns through it to address 0. This "
          "works, and takes %.2f ms at 16 MHz."
          % ((FLASH_SIZE - fuses.boot_section) / 2 / 16_000))


# ---- Images ----------------------------------------------------------------

def read_hex(path):
    """Intel HEX to {address: byte}."""
    try:
        with open(path, "rb") as f:
            lines = f.read().split(b"\n")
    except OSError as e:
        raise Unfit("cannot read %s: %s" % (path, e.strerror))
    data, base, ended = {}, 0, False
    for number, line in enumerate(lines, 1):
        line = line.strip()
        if not line:
            continue
        where = "%s, line %d: " % (path, number)
        if ended:
            raise Unfit(where + "text after the end record")
        try:
            if line[:1] != b":":
                raise ValueError
            record = bytes.fromhex(line[1:].decode("ascii"))
        except ValueError:
            raise Unfit(where + "not Intel HEX")
        if len(record) < 5 or len(record) != record[0] + 5:
            raise Unfit(where + "wrong length")
        if sum(record) & 255:
            raise Unfit(where + "wrong checksum")
        address, kind = record[1] << 8 | record[2], record[3]
        body = record[4:-1]
        if kind == 0:
            for k, value in enumerate(body):
                at = base + (address + k & 0xFFFF)
                if data.setdefault(at, value) != value:
                    raise Unfit(where + "address 0x%04X twice, with different "
                                        "values" % at)
        elif kind == 1:
            ended = True
        elif kind in (2, 4) and len(body) == 2:
            base = int.from_bytes(body, "big") << (4 if kind == 2 else 16)
        elif kind not in (3, 5):
            raise Unfit(where + "unknown kind of record %02X" % kind)
    if not ended:
        raise Unfit(path + ": the end record is missing, so the file is not "
                           "complete")
    return data


def is_jump(low, high):
    """JMP or RJMP"""
    word = low | high << 8
    return word & 0xFE0E == 0x940C or word & 0xF000 == 0xC000


def load_image(path, with_boot_loader=False):
    """The flash contents from address 0 on, in whole pages, without the
    empty ones at the end: a file made from a whole flash has them. With a
    boot loader, the program may be missing."""
    data = read_hex(path)
    if not data:
        raise Unfit(path + ": no data in it")
    if max(data) >= FLASH_SIZE:
        raise Unfit("%s: data at 0x%X, but the flash ends at 0x%X"
                    % (path, max(data), FLASH_SIZE - 1))
    size = len(data)
    if with_boot_loader:
        start = [data.get(LOADER_START + k, 0xFF) for k in (0, 1)]
        # What compiled programs begin with: a jump, or CLR R1.
        if not is_jump(*start) and start != [0x11, 0x24]:
            raise Unfit("%s: nothing at 0x%04X that looks like the beginning "
                        "of a boot loader" % (path, LOADER_START))
        if min(data) >= LOADER_START:
            data[0] = data[1] = 0xFF
    if 0 not in data or 1 not in data:
        raise Unfit(path + ": nothing at address 0, where a program starts")
    last = max(address for address, value in data.items()
               if value != 0xFF or address < 2)
    image = bytearray(b"\xff" * ((last // PAGE + 1) * PAGE))
    for address, value in data.items():
        if address <= last:
            image[address] = value
    # The reset vector
    if not is_jump(image[0], image[1]) and not (
            with_boot_loader and is_empty(image[:LOADER_START])):
        raise Unfit(path + ": no jump at address 0, so this is not a program "
                           "for an AVR")
    return bytes(image), size


def show_image(options):
    image = options.image
    print("%s: %d bytes, %d %% of the flash" % (
        options.hex, options.size, 100 * options.size // FLASH_SIZE))
    if options.with_boot_loader and is_empty(image[:LOADER_START]):
        print("It has a boot loader at 0x%04X, and no program: the loader "
              "will wait for one." % LOADER_START)
    elif options.with_boot_loader:
        print("It has a boot loader at 0x%04X and a program." % LOADER_START)
        if not image.startswith(avr_image.COMPLETE, MARK_START):
            print("There is no mark at 0x%04X that the program is complete. "
                  "The boot loader\nrx_f801_boot would not start it."
                  % MARK_START)
    elif avr_image.is_sealed(image):
        print("The boot loader rx_f801_boot would take it.")


# ---- The commands ----------------------------------------------------------

def progress(what, done, whole):
    if sys.stderr.isatty():
        sys.stderr.write("\r%s %3d %%%s" % (what, 100 * done // whole,
                                           "\n" if done == whole else ""))
        sys.stderr.flush()


def start(programmer):
    programmer.synchronise()
    programmer.check_firmware()
    programmer.enter()
    signature = programmer.signature()
    print("Signature      %s  %s" % (
        signature.hex(" ").upper(), CHIPS.get(signature, "another chip")))
    return signature


def do_identify(programmer, _):
    signature = start(programmer)
    print("Programmer     version %d.%d, SCK at most %d kHz" % (
        programmer.parameter(0x81), programmer.parameter(0x82),
        500 // programmer.parameter(0xA2)))
    if signature not in CHIPS:
        raise Failure("fuses and lock bits of this chip may mean something "
                      "else than those of an ATmega328P: not shown")
    fuses = programmer.fuses()
    print("\n".join(fuses.describe()))
    show_misfits(fuses)
    show_start(fuses, read_boot_section(programmer, fuses))


def read_all(programmer, read, size, what):
    data = b""
    while len(data) < size:
        data += read(len(data), BLOCK)
        progress(what, len(data), size)
    return data


def save(path, data):
    try:
        with open(path, "xb") as f:
            f.write(data)
    except OSError as e:
        raise Failure("cannot write %s: %s" % (path, e.strerror))
    print("%s: %d bytes%s" % (path, len(data), ", all empty (FF)"
                              if data.count(255) == len(data) else ""))


def do_read(programmer, options):
    if start(programmer) not in CHIPS:
        raise Failure("this tool knows the memory of an ATmega328P only")
    if programmer.fuses().is_read_protected:
        raise Failure("the lock bits protect this chip: what can be read is "
                      "not its contents. No file was written. Only an erase "
                      "removes them, together with everything else")
    if options.flash:
        save(options.flash, read_all(programmer, programmer.read_flash,
                                     FLASH_SIZE, "Reading flash"))
    if options.eeprom:
        save(options.eeprom, read_all(programmer, programmer.read_eeprom,
                                      EEPROM_SIZE, "Reading EEPROM"))
    print("If the device has been in use, this can contain settings and "
          "identifiers of its owner:\ndo not pass it on without a look.")


def compare(programmer, image, first, last):
    for at in range(first, last, PAGE):
        found = programmer.read_flash(at, PAGE)
        wanted = image[at:at + PAGE]
        if found != wanted:
            k = next(k for k in range(PAGE) if found[k] != wanted[k])
            raise Failure("wrong after writing: at 0x%04X there is %02X and "
                          "not %02X" % (at + k, found[k], wanted[k]))


def write_image(programmer, image):
    """Page 0 comes when all others are known to be right. If there is a
    boot loader, the page after which it starts the program comes last."""
    pages = [at for at in range(PAGE, len(image), PAGE)
             if not is_empty(image[at:at + PAGE])]
    last = [0] if image[:PAGE] != b"\xff" * PAGE else []
    if len(image) > LOADER_START and MARK_START in pages:
        pages.remove(MARK_START)
        last.append(MARK_START)
    for k, at in enumerate(pages, 1):
        programmer.write_page(at, image[at:at + PAGE])
        progress("Writing", k, len(pages))
    for at in range(0, len(image), PAGE):
        if at not in last:
            compare(programmer, image, at, at + PAGE)
            progress("Comparing", at + PAGE, len(image))
    for at in last:
        programmer.write_page(at, image[at:at + PAGE])
        compare(programmer, image, at, at + PAGE)


def erase_again(programmer):
    """An empty chip does nothing. One with half a program runs into it even
    if page 0 is empty: empty flash is no instruction that stops."""
    try:
        programmer.synchronise()
        programmer.enter()
        programmer.erase()
        programmer.leave()
    except Failure as e:
        return ("The chip may hold a part of the program, and may run it: do "
                "not use the device before a write has succeeded. Erasing it "
                "again did not work either (%s)" % e)
    return "The chip is empty now"


def do_write(programmer, options):
    image = options.image
    if start(programmer) not in CHIPS:
        raise Failure("only an ATmega328P or ATmega328 is written. Nothing "
                      "was changed")
    fuses = programmer.fuses()
    show_misfits(fuses)
    if options.with_boot_loader:
        if not fuses.starts_in_boot_section \
                or fuses.boot_section != LOADER_START:
            raise Failure("the fuses make this chip start at 0x%04X and not "
                          "at 0x%04X, where the image has its boot loader. "
                          "Nothing was changed" % (
                              fuses.boot_section
                              if fuses.starts_in_boot_section else 0,
                              LOADER_START))
    elif fuses.starts_in_boot_section:
        if len(image) > fuses.boot_section:
            raise Failure("the program reaches into the boot section, where "
                          "this chip starts. If that is a boot loader, add "
                          "--with-boot-loader. Nothing was changed")
        now = read_boot_section(programmer, fuses)
        if now is None or not is_empty(now):
            print("WARNING: %s in the boot section of this chip. It will be "
                  "erased with everything\nelse, and the image has none. "
                  "After this, the chip takes programs from a programmer\n"
                  "only, and no longer over its serial line."
                  % ("there may be a boot loader" if now is None
                     else "there is something, probably a boot loader,"))
    print("Erasing. The EEPROM is %s." % (
        "kept" if fuses.is_eeprom_kept else "erased too"), flush=True)
    try:
        programmer.erase()
        write_image(programmer, image)
    except Failure as e:
        raise Failure("%s.\nWhat was on the chip is gone. %s"
                      % (e, erase_again(programmer)))
    except KeyboardInterrupt:
        raise Failure("stopped.\nWhat was on the chip is gone. "
                      + erase_again(programmer))
    print("Written and compared: %d bytes." % options.size)
    if options.with_boot_loader:
        print("The chip starts with the boot loader at 0x%04X." % LOADER_START)
    elif fuses.starts_in_boot_section:
        show_start(fuses, b"")


def main(arguments=None):
    parser = argparse.ArgumentParser(
        description="Read and write an ATmega328P through the programmer of "
                    "spike 7. Never writes fuses or lock bits.",
        epilog="Exit status: 0 done, 1 did not work, 2 wrong call or unfit "
               "image, and nothing was touched.")
    parser.add_argument("--port", help="serial port of the ESP8266 devkit")
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("identify", help="show signature, fuses, lock bits")
    p = commands.add_parser("read", help="copy flash and EEPROM into files")
    p.add_argument("--flash", metavar="FILE")
    p.add_argument("--eeprom", metavar="FILE")
    p = commands.add_parser("write", help="erase, write, read back, compare")
    p.add_argument("hex", metavar="IMAGE.hex")
    p.add_argument("--erase", action="store_true",
                   help="has to be given: what is on the chip will be lost")
    write = p
    p = commands.add_parser("check", help="look at an image only")
    p.add_argument("hex", metavar="IMAGE.hex")
    for p in (p, write):
        p.add_argument("--with-boot-loader", action="store_true",
                       help="the image has a boot loader at 0x7800")
    options = parser.parse_args(arguments)

    programmer = None
    try:
        if options.command in ("write", "check"):
            options.image, options.size = load_image(
                options.hex, options.with_boot_loader)
            show_image(options)
        if options.command == "check":
            return 0
        if options.command == "write" and not options.erase:
            raise Unfit("writing needs an empty chip. Add --erase if "
                        "everything that is on it may be lost: its program, "
                        "which cannot be had back unless you have read it, "
                        "and usually the EEPROM too")
        if options.command == "read":
            files = [f for f in (options.flash, options.eeprom) if f]
            if not files or len(set(files)) < len(files):
                raise Unfit("say where to: --flash FILE, --eeprom FILE, or "
                            "both")
            for f in files:
                if os.path.lexists(f):
                    raise Unfit("%s exists already" % f)
        if not options.port:
            raise Unfit("--port is missing")

        programmer = Programmer(options.port)
        {"identify": do_identify, "read": do_read,
         "write": do_write}[options.command](programmer, options)
        programmer.leave()
        return 0
    except Unfit as e:
        print("avr_isp: %s. Nothing was touched." % e, file=sys.stderr)
        return 2
    except (Failure, KeyboardInterrupt) as e:
        if programmer:
            try:
                programmer.leave()
            except (Failure, KeyboardInterrupt):
                pass                        # the programmer does it itself
        print("avr_isp: %s." % (e or "stopped"), file=sys.stderr)
        return 1
    finally:
        if programmer:
            programmer.close()


if __name__ == "__main__":
    sys.exit(main())
