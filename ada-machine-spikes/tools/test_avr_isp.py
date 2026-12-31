#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
"""Self-test for avr_isp.py, no hardware needed.

Usage: test_avr_isp.py <path to host_test/bin/isp_over_pipe>

isp_over_pipe is spike 7's firmware on a simulated ATmega328P. This script
gives it a pseudo-terminal for a serial port, and runs the tool on that. It
judges by the chip's memory, which isp_over_pipe writes to a file at the end,
and by what the simulated chip has to complain about.
"""
import os
import pty
import random
import re
import signal
import subprocess
import sys
import tempfile
import threading
import time
import tty

import avr_image

HERE = os.path.dirname(os.path.abspath(__file__))
TOOL = os.path.join(HERE, "avr_isp.py")
FIRMWARE = os.path.abspath(sys.argv[1])
FLASH = 32768
failures = 0

# A shell starts background jobs with SIGINT ignored, and the tool would inherit
# that: Ctrl-C would do nothing.
signal.signal(signal.SIGINT, signal.default_int_handler)


def check(name, ok, detail=""):
    global failures
    print(("PASS  " if ok else "FAIL  ") + "avr_isp.py: " + name
          + (": " + detail if detail and not ok else ""))
    if not ok:
        failures += 1


class Run:
    """One run of the tool against one chip."""

    def __init__(self, arguments, chip="", port=True, stop=False):
        dump = os.path.join(folder, "dump.bin")
        ours, theirs = pty.openpty()
        tty.setraw(theirs)
        firmware = subprocess.Popen(
            [FIRMWARE, dump] + chip.split(), stdin=ours, stdout=ours,
            stderr=subprocess.PIPE)
        command = [sys.executable, TOOL]
        if port:
            command += ["--port", os.ttyname(theirs)]
        tool = subprocess.Popen(command + arguments, stdout=subprocess.PIPE,
                                stderr=subprocess.PIPE, text=True)
        first = ""
        if stop:                        # Ctrl-C while it erases or writes
            while "Erasing" not in first:
                first += tool.stdout.readline()
            time.sleep(0.1)
            tool.send_signal(signal.SIGINT)
        try:
            self.out, self.err = tool.communicate(timeout=120)
            self.out = first + self.out
        except subprocess.TimeoutExpired:
            tool.kill()
            self.out, self.err = tool.communicate()
            self.err += "TIMED OUT"
        self.status = tool.returncode
        os.close(theirs)
        os.close(ours)
        # The last closed end of the terminal ends the firmware's input.
        try:
            log = firmware.communicate(timeout=30)[1].decode()
        except subprocess.TimeoutExpired:
            firmware.kill()
            log = firmware.communicate()[1].decode() + " KILLED"
        m = re.search(r"offences (\d+) erased (\d+) pages (\d+) free (\w+)",
                      log)
        self.offences, self.erased, self.pages = (
            map(int, m.groups()[:3]) if m else (-1, -1, -1))
        self.free = bool(m) and m[4] == "TRUE"
        with open(dump, "rb") as f:
            memory = f.read()
        self.flash, self.eeprom = memory[:FLASH], memory[FLASH:]
        self.log = log

    def expect(self, name, status, text="", erased=0, also=True):
        both = self.out + self.err
        check(name, self.status == status and text in both
              and self.erased == erased and self.offences == 0 and self.free
              and "Traceback" not in both and also,
              "exit %s, %s\n%s" % (self.status, self.log.strip(), both))


def other_programmer():
    """Answers like a boot loader: every command is fine."""
    ours, theirs = pty.openpty()
    tty.setraw(theirs)
    seen = bytearray()

    def serve():
        try:
            while True:
                data = os.read(ours, 100)
                if not data:
                    return
                seen.extend(data)
                os.write(ours, b"\x14\x00\x10" if data[0] == 0x41
                         else b"\x14\x10")
        except OSError:
            pass
    threading.Thread(target=serve, daemon=True).start()
    p = subprocess.run([sys.executable, TOOL, "--port", os.ttyname(theirs),
                        "identify"], capture_output=True, text=True)
    check("not our firmware", p.returncode == 1 and 0x50 not in seen
          and "not the programmer of spike 7" in p.stderr, p.stderr)
    os.close(theirs)


def hex_file(data, name="image.hex", first=0, damage=None):
    lines = []
    for at in range(0, len(data), 16):
        a, part = first + at, data[at:at + 16]
        if at % 0x10000 == 0 and a >= 0x10000:
            lines.append(bytes([2, 0, 0, 4, a >> 24, a >> 16 & 255]))
        lines.append(bytes([len(part), a >> 8 & 255, a & 255, 0]) + part)
    lines.append(bytes([0, 0, 0, 1]))
    text = "".join(":%s%02X\n" % (x.hex().upper(), -sum(x) & 255)
                   for x in lines)
    if damage:
        text = damage(text)
    path = os.path.join(folder, name)
    with open(path, "w") as f:
        f.write(text)
    return path


def path(name):
    return os.path.join(folder, name)


def contents(name):
    with open(path(name), "rb") as f:
        return f.read()


with tempfile.TemporaryDirectory() as folder:
    rnd = random.Random(328)
    program = b"\x0c\x94\x34\x00" + bytes(rnd.randrange(256)
                                          for _ in range(2000))
    gap = program + b"\xff" * 1500 + b"\x01\x02\x03"
    full = program + bytes(rnd.randrange(256)
                           for _ in range(FLASH - len(program)))
    image = hex_file(program)
    old = b"\x0c\x94" + bytes(i * 13 & 255 for i in range(FLASH - 2))
    with open(path("old.bin"), "wb") as f:
        f.write(old)
    OLD = "flash=" + path("old.bin")
    with open(path("empty.bin"), "wb") as f:
        f.write(b"\xff" * FLASH)
    EMPTY = "flash=" + path("empty.bin")

    # identify
    r = Run(["identify"], OLD)
    r.expect("identify", 0, "1E 95 0F  ATmega328P",
             also=r.flash == old and "fit spike 5" in r.out
             and "do NOT" not in r.out)
    r = Run(["identify"], "rom_text=1 low=98 high=222 extended=253 lock=239")
    r.expect("identify an Uno's chip, with garbage first", 0,
             "Low fuse       62",
             also="internal oscillator, 8 MHz" in r.out
             and "divided by 8               yes" in r.out
             and "in the boot section" in r.out
             and "from 0x7E00, 512 bytes" in r.out
             and "2.7 V" in r.out and "Lock bits      EF" in r.out
             and "do NOT fit" in r.out and "crystal" in r.out)
    r = Run(["identify"], "low=255 high=218 extended=255 " + EMPTY)
    r.expect("identify the RX-F801 as it was found", 0, "fit spike 5",
             also="do NOT" not in r.out and "starts at 0x7800" in r.out
             and "This works" in r.out and "0.06 ms" in r.out)
    r = Run(["identify"], "low=191 high=193 extended=252")
    r.expect("identify other unfit fuses", 0, "do NOT fit",
             also="watchdog is always on" in r.out and "4.3 V" in r.out
             and "channel 2" in r.out
             and "erasing keeps the EEPROM   yes" in r.out
             and "from 0x7000, 4096 bytes" in r.out)
    r = Run(["identify"], OLD + " high=218")
    r.expect("identify a chip with a boot loader", 0, "There is a boot loader",
             also="is empty" not in r.out and r.flash == old)
    r = Run(["identify"], OLD + " high=218 lock=252")
    r.expect("identify, boot section not readable", 0, "cannot be read",
             also="is empty" not in r.out)
    Run(["identify"], "restart_after=2").expect(
        "programmer restarted after its first answer", 0, "1E 95 0F")
    Run(["identify"], "there=false").expect(
        "identify nothing", 1, "no answer from the chip")
    Run(["identify"], "cpu_hz=128000").expect(
        "identify a slow chip", 0, "SCK at most 20 kHz")
    Run(["identify"], "signature=37894").expect(        # 94 06
        "identify another chip", 1, "1E 94 06  another chip")

    # read
    files = ["read", "--flash", path("f.bin"), "--eeprom", path("e.bin")]
    r = Run(files, OLD + " rom_text=1")
    r.expect("read", 0, "do not pass it on",
             also=contents("f.bin") == old == r.flash
             and contents("e.bin") == r.eeprom)
    Run(files, OLD).expect("read into files that exist", 2, "exists already")
    files = ["read", "--flash", path("g.bin")]
    r = Run(files, OLD + " lock=252")
    r.expect("read a protected chip", 1, "not its contents",
             also=not os.path.exists(path("g.bin")))
    r = Run(files, OLD + " lost_after=5000")
    r.expect("read, chip lost", 1, "does not answer any more",
             also=not os.path.exists(path("g.bin")))
    Run(["read"]).expect("read into nothing", 2, "--flash FILE")

    # write
    r = Run(["write", image], OLD)
    r.expect("write without --erase", 2, "Add --erase", also=r.flash == old)
    write = ["write", image, "--erase"]
    r = Run(write, OLD + " rom_text=1")
    r.expect("write", 0, "Written and compared: 2004 bytes", 1,
             r.flash == program.ljust(FLASH, b"\xff") and r.pages == 16
             and r.eeprom == b"\xff" * 1024)
    r = Run(["write", hex_file(gap, "gap.hex"), "--erase"],
            OLD + " lock=252 high=209")
    r.expect("write with a gap, to a protected chip", 0, "EEPROM is kept", 1,
             r.flash == gap.ljust(FLASH, b"\xff") and r.pages == 17
             and r.eeprom != b"\xff" * 1024)
    r = Run(["write", hex_file(full, "full.hex"), "--erase"], OLD)
    r.expect("write the whole flash", 0, "32768 bytes", 1, r.flash == full)
    r = Run(["write", path("full.hex"), "--erase"], OLD + " high=222")
    r.expect("no program over the boot section that starts", 1,
             "Nothing was changed", also=r.flash == old)
    r = Run(["write", hex_file(program.ljust(FLASH, b"\xff"), "back.hex"),
             "--erase"], OLD + " high=218")
    r.expect("a whole flash with an empty boot section", 0,
             "Written and compared", 1,
             r.flash == program.ljust(FLASH, b"\xff") and r.pages == 16)

    # A boot loader
    loader = b"\x11\x24" + bytes(rnd.randrange(256) for _ in range(1900))
    combined = (program.ljust(0x7780, b"\xff")
                + b"Ada ok\r\n".ljust(128, b"\xff") + loader)
    both = hex_file(combined, "both.hex")
    with_loader = ["--erase", "--with-boot-loader"]
    r = Run(["write", both, "--erase"], OLD + " high=218")
    r.expect("a boot loader, without the option", 1, "add --with-boot-loader",
             also="Nothing was changed" in r.err and r.flash == old)
    r = Run(["write", both] + with_loader, OLD + " high=218")
    r.expect("a boot loader and a program", 0, "Written and compared", 1,
             r.flash == combined.ljust(FLASH, b"\xff") and r.pages == 16 + 1 + 15
             and "WARNING" not in r.out and "is empty" not in r.out
             and "starts with the boot loader" in r.out)
    alone = hex_file(loader, "loader.hex", 0x7800)
    r = Run(["write", alone] + with_loader, OLD + " high=218")
    r.expect("a boot loader alone", 0, "will wait for one", 1,
             r.flash == (b"\xff" * 0x7800 + loader).ljust(FLASH, b"\xff")
             and r.pages == 15)
    for high, start in ((222, 0x7E00), (216, 0x7000), (219, 0), (209, 0)):
        r = Run(["write", both] + with_loader, OLD + " high=%d" % high)
        r.expect("a boot loader, but the chip starts at 0x%04X" % start, 1,
                 "start at 0x%04X and not at 0x7800" % start,
                 also="Nothing was changed" in r.err and r.flash == old)
    r = Run(["write", both] + with_loader,
            OLD + " high=218 restart_after=3000")
    r.expect("a boot loader, programmer restarted", 1, "The chip is empty now",
             2, r.flash == b"\xff" * FLASH)
    r = Run(["write", both] + with_loader, OLD + " high=218 lost_after=3500")
    r.expect("a boot loader, chip lost", 1, "do not use the device", 1,
             r.flash[:128] == b"\xff" * 128)
    r = Run(["write", both] + with_loader, OLD + " high=218 bad_cell=30600")
    r.expect("a boot loader, its mark does not hold", 1,
             "wrong after writing: at 0x7788", 2, r.flash == b"\xff" * FLASH)
    r = Run(["write", both] + with_loader, OLD + " high=218 bad_cell=1")
    r.expect("a boot loader, page 0 does not hold: no mark", 1,
             "wrong after writing: at 0x0001", 2, r.pages < 32)
    r = Run(write, OLD + " high=218")
    r.expect("a program over a boot loader", 0, "WARNING: there is something", 1,
             r.flash == program.ljust(FLASH, b"\xff")
             and r.out.index("WARNING") < r.out.index("Erasing")
             and "It is empty" in r.out)
    r = Run(write, OLD + " high=218 lock=252")
    r.expect("a program over what cannot be read", 0,
             "WARNING: there may be a boot", 1)
    r = Run(write, EMPTY + " high=218")
    r.expect("a program, no boot loader before", 0, "It is empty", 1,
             "WARNING" not in r.out)
    for name, data in (("none", program), ("empty", program.ljust(FLASH, b"\xff")),
                       ("rubbish", program.ljust(0x7800, b"\xff") + b"\1\2")):
        r = Run(["write", hex_file(data, "n.hex")] + with_loader,
                OLD + " high=218")
        r.expect("the option, but no boot loader: " + name, 2,
                 "beginning of a boot loader", also=r.flash == old)
    Run(["check", both, "--with-boot-loader"], port=False).expect(
        "check a boot loader and a program", 0, "at 0x7800 and a program")
    Run(["check", hex_file(program.ljust(0x7800, b"\xff") + loader, "n.hex"),
         "--with-boot-loader"], port=False).expect(
        "check a program without the mark", 0, "not start it")
    Run(["check", alone], port=False).expect(
        "check a boot loader without the option", 2, "nothing at address 0")
    marked = hex_file(avr_image.seal(program.ljust(16 * 128, b"\xff")), "m.hex")
    Run(["check", marked], port=False).expect(
        "check an update", 0, "The boot loader rx_f801_boot would")

    r = Run(write, OLD + " signature=38166")            # 95 16
    r.expect("write to another chip", 1, "Nothing was changed",
             also=r.flash == old)
    Run(write, "there=false").expect("write to nothing", 1,
                                     "no answer from the chip")
    r = Run(write, OLD + " lost_after=1000")
    r.expect("write, chip lost", 1, "do not use the device", 1,
             r.flash[:128] == b"\xff" * 128)
    # Sync, mark, enter, signature, fuses: some 60 bytes. Then pages of 137.
    r = Run(write, OLD + " restart_after=1000")
    r.expect("write, programmer restarted", 1, "The chip is empty now", 2,
             r.flash == b"\xff" * FLASH)
    r = Run(write, OLD + " restart_after=25")
    r.expect("programmer restarted before the erase", 1,
             "from the programmer", also=r.flash == old)

    r = Run(write, OLD + " bad_cell=1000")
    r.expect("write, a bit does not hold", 1, "The chip is empty now", 2,
             also="wrong after writing: at 0x03E8" in r.err
             and r.flash == b"\xff" * FLASH)
    r = Run(["write", path("full.hex"), "--erase"], OLD + " slow=3", stop=True)
    r.expect("write, stopped with Ctrl-C", 1, "The chip is empty now", 2,
             r.flash == b"\xff" * FLASH)

    # The image
    def unfit(name, file, text):
        r = Run(["write", file, "--erase"], OLD)
        r.expect(name, 2, text, also=r.flash == old)
    unfit("image too large", hex_file(full + b"\0", "big.hex"),
          "the flash ends")
    unfit("image for an ESP or ARM", hex_file(b"\xe9\x05" + program, "x.hex"),
          "no jump at address 0")
    unfit("image that starts later", hex_file(program, "l.hex", 0x7000),
          "nothing at address 0")
    unfit("image behind 64 KB", hex_file(program, "h.hex", 0x800000),
          "the flash ends")
    unfit("wrong checksum", hex_file(program, "c.hex", 0,
                                     lambda t: t.replace("9434", "9435", 1)),
          "line 1: wrong checksum")
    unfit("image cut off", hex_file(program, "e.hex", 0,
                                    lambda t: t[:len(t) // 88 * 44]),
          "end record is missing")
    unfit("not Intel HEX", TOOL, "not Intel HEX")
    unfit("no such file", path("none.hex"), "cannot read")
    Run(["check", image], port=False).expect(
        "check", 0, "2004 bytes, 6 % of the flash")
    Run(["identify"], port=False).expect("no port", 2, "--port is missing")

    # Something else at the port
    other_programmer()
    p = subprocess.run([sys.executable, TOOL, "--port", path("none"),
                        "identify"], capture_output=True, text=True)
    check("port that does not exist", p.returncode == 1
          and "cannot open the port" in p.stderr, p.stderr)

print("test_avr_isp: " + ("FAILED" if failures else "all checks passed"))
sys.exit(1 if failures else 0)
