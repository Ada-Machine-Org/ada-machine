#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
"""Print what the test of the RX-F801's radio chip has found (Python 3, stdlib
only).

Usage:  radio_report.py EEPROM_FILE

rx_f801_radio_test/ stores its findings in the EEPROM. Read that with
    avr_isp.py --port PORT read --eeprom EEPROM_FILE

The order of the bytes is that of Radio_Report.Encode.

Exit status: 0 all checks passed, 1 a check failed, 2 there is no result.
"""
import struct
import sys

SIZE, FORMAT, MARK = 182, 1, b"CC25"
CHECKS = ["the chip answers", "registers and memory", "output GDO0",
          "crystal", "synthesizer", "receiver"]
OUTCOMES = ["not run", "passed", "FAILED"]
REGISTERS = """IOCFG2 IOCFG1 IOCFG0 FIFOTHR SYNC1 SYNC0 PKTLEN PKTCTRL1
PKTCTRL0 ADDR CHANNR FSCTRL1 FSCTRL0 FREQ2 FREQ1 FREQ0 MDMCFG4 MDMCFG3 MDMCFG2
MDMCFG1 MDMCFG0 DEVIATN MCSM2 MCSM1 MCSM0 FOCCFG BSCFG AGCCTRL2 AGCCTRL1
AGCCTRL0 WOREVT1 WOREVT0 WORCTRL FREND1 FREND0 FSCAL3 FSCAL2 FSCAL1 FSCAL0
RCCTRL1 RCCTRL0 FSTEST PTEST AGCTEST TEST2 TEST1 TEST0""".split()
RESET = bytes.fromhex(
    "292E3F07D391FF0445000 00F005EC4EC8C220222F8470730".replace(" ", "")
    + "04366C03409187 6BF85610A90A200D4100597F3F88310B".replace(" ", ""))
FIRST_UNJUDGED = 0x27


class NoResult(Exception):
    pass


def checksum(data):
    crc = 0xFFFF
    for byte in data:
        crc ^= byte << 8
        for _ in range(8):
            crc = (crc << 1 ^ (0x1021 if crc & 0x8000 else 0)) & 0xFFFF
    return crc


class Report:
    def __init__(self, data):
        if data[:4] != MARK:
            raise NoResult(
                "the EEPROM is erased: the test has not got to its end yet. "
                "It takes about 5 seconds from power-up"
                if data[:SIZE] == b"\xff" * SIZE else
                "this is not a result of the radio test")
        if len(data) < SIZE or data[4] != FORMAT or data[5] != SIZE:
            raise NoResult("the result has another format than this tool")
        if checksum(data[:SIZE - 2]) != data[SIZE - 2] << 8 | data[SIZE - 1]:
            raise NoResult("the result is incomplete: it was read, or the "
                           "power went, while it was written. Let the test "
                           "run again")
        self.data, self.at = data, 6
        self.run = self.count()
        self.results = [self.byte() for _ in CHECKS]
        self.so = self.byte()
        self.rounds = self.count()
        self.status_errors = self.count()
        self.part_errors = self.count()
        self.version_errors = self.count()
        self.status, self.part, self.version = (
            self.byte(), self.byte(), self.byte())
        self.registers = bytes(self.byte() for _ in REGISTERS)
        self.reset_errors = self.count()
        self.written = self.count()
        self.write_errors = self.count()
        self.wrong_bits = self.byte()
        self.table_errors = self.count()
        self.fill_full, self.fill_empty = self.byte(), self.byte()
        self.toggles = self.count()
        self.low_errors, self.high_errors = self.count(), self.count()
        self.ticks_per_ms = self.count()
        self.start_ticks = self.count()
        self.periods, self.clock_ticks = self.count(), self.count()
        self.points = [[self.byte() for _ in range(6)] for _ in range(8)]
        self.lock_errors = self.count()
        self.state_errors = self.count()
        self.detector_high = self.count()
        self.samples, self.not_receiving = self.count(), self.count()
        self.band = [struct.unpack("3b", bytes(self.byte() for _ in range(3)))
                     for _ in range(8)]
        assert self.at == SIZE - 2

    def byte(self):
        self.at += 1
        return self.data[self.at - 1]

    def count(self):
        return self.byte() << 8 | self.byte()


def dbm(code):
    return code / 2 - 72


def frequency(channel):
    return 2400.0 + channel * 0.33008


def about_answers(r):
    if r.so == 1:
        yield ("SO is low although the chip is not selected: a short circuit "
               "to GND, or the chip's output is broken")
    elif r.so == 2:
        yield ("SO is high although the chip is not selected: a short "
               "circuit to the supply, or the chip's output is broken")
    elif r.so == 3:
        yield ("Nobody drives SO when the chip is selected: the chip has no "
               "supply, is dead, or a line (CSN, SO) is interrupted")
    elif r.so == 4:
        yield ("The chip drives SO high and does not get ready: it lives, "
               "but its crystal does not run, or its core has no voltage")
    if r.so:
        return
    yield "part number %02X (80), version %02X (03)" % (r.part, r.version)
    if r.version != 3 and not r.version_errors:
        yield ("The version differs from the data sheet: another revision, "
               "or a compatible chip. This alone is no fault")
    yield ("in %d rounds: %d wrong status bytes%s, %d wrong part numbers, %d "
           "changes of the version"
           % (r.rounds, r.status_errors,
              " (last %02X, should be 0F)" % r.status
              if r.status_errors else "", r.part_errors, r.version_errors))
    errors = r.status_errors + r.part_errors + r.version_errors
    if errors and r.part_errors == r.rounds:
        yield "Something answers, but it is no CC2500, or the lines are mixed up"
    elif errors:
        yield ("It answers, but not reliably: a contact, the supply, or a "
               "damaged input or output")


def about_memory(r):
    for a, (name, got) in enumerate(zip(REGISTERS, r.registers)):
        if got != RESET[a]:
            yield ("%s is %02X after a reset, the data sheet says %02X%s"
                   % (name, got, RESET[a],
                      "" if a < FIRST_UNJUDGED
                      else " (for test only, does not count)"))
    yield ("%d of %d register values wrong when read back%s"
           % (r.write_errors, r.written,
              ", bits %s" % format(r.wrong_bits, "08b")
              if r.write_errors else ""))
    yield "%d of 96 bytes in PATABLE wrong" % r.table_errors
    yield ("FIFO: %d bytes counted after writing 48, %d after flushing"
           % (r.fill_full & 0x7F, r.fill_empty & 0x7F))


def about_gdo0(r):
    yield ("%d times each way: not low %d times, not high %d times"
           % (r.toggles, r.low_errors, r.high_errors))
    if r.low_errors or r.high_errors:
        yield ("The rest of the chip can be good. Spike 5 needs this line to "
               "know when a packet is there")


def about_crystal(r):
    if not r.ticks_per_ms:
        return
    if r.results[3] == 2 and not r.periods and not r.clock_ticks \
            and r.results[2] == 1:
        yield "It does not start again after it was switched off"
        return
    yield ("starts in %.0f us (typical 150)"
           % (r.start_ticks * 1000 / r.ticks_per_ms))
    if r.start_ticks * 1000 < 20 * r.ticks_per_ms:
        yield ("That is so fast that it perhaps never stopped. Not a fault "
               "by itself")
    if not r.periods:
        yield "frequency not measured, since GDO0 does not work"
    elif not r.clock_ticks:
        yield "no clock comes out at GDO0"
    else:
        hertz = r.periods * 192 * r.ticks_per_ms * 1000 / r.clock_ticks
        ppm = (hertz / 26e6 - 1) * 1e6
        yield ("%.4f MHz, %+.0f ppm from 26 MHz, measured by the "
               "ATmega328P's crystal; good for about 200 ppm" % (hertz / 1e6, ppm))
        if 250 < abs(ppm) <= 1000:
            yield ("Unusually far off: with a transmitter there could be no "
                   "reception, or only a poor one")


def about_synthesizer(r):
    for channel, f3, f2, f1, state, vco in r.points:
        yield ("%.0f MHz: %s   FSCAL %02X %02X %02X, MARCSTATE %02X, "
               "VCO_VC_DAC %02X"
               % (frequency(channel),
                  "locked " if f1 & 0x3F != 0x3F and state == 1
                  else "NO LOCK", f3, f2, f1, state, vco))
    yield ("reception not reached %d times of 8; lock detector high %d times "
           "of 8 (for information)" % (r.state_errors, r.detector_high))


def about_receiver(r):
    yield "%d readings in each part of the band, in dBm:" % r.samples
    for n, (least, average, most) in enumerate(r.band):
        yield ("%.0f to %.0f MHz: least %4.0f, average %4.0f, most %4.0f"
               % (frequency(32 * n), frequency(32 * n + 28), dbm(least),
                  dbm(average), dbm(most)))
    if r.not_receiving:
        yield "not in reception %d times (a few are normal)" % r.not_receiving
    top = max(most for _, _, most in r.band)
    if r.results[5] == 1:
        yield ("Something at %.0f dBm was heard, so signals get in through "
               "the antenna" % dbm(top) if dbm(top) > -80 else
               "Only noise was heard. That is right in a quiet place, but a "
               "receiver with a broken input looks the same: repeat it with "
               "a WiFi or Bluetooth device in use beside the antenna")


ABOUT = [about_answers, about_memory, about_gdo0, about_crystal,
         about_synthesizer, about_receiver]


def show(r):
    print("Result of run %d since the EEPROM was erased" % r.run)
    for n, (name, result, about) in enumerate(zip(CHECKS, r.results, ABOUT)):
        print("\n%d. %-22s %s" % (n + 1, name, OUTCOMES[result]))
        if result or n == 0 or (n == 3 and r.ticks_per_ms):
            for line in about(r):
                print("   " + line)
    failed = [n for n, result in enumerate(r.results) if result == 2]
    print()
    if failed:
        print("VERDICT: check %d failed first: %s"
              % (failed[0] + 1, CHECKS[failed[0]]))
        if r.so == 4:
            print("   The chip lives, but does not get ready.")
        return 1
    print("VERDICT: all good as far as can be told without a transmitter. "
          "Not tested:\n   transmitting, and how well it receives.")
    return 0


def main():
    if len(sys.argv) != 2 or sys.argv[1].startswith("-"):
        print(__doc__, file=sys.stderr)
        return 2
    try:
        with open(sys.argv[1], "rb") as f:
            report = Report(f.read())
    except (OSError, NoResult) as e:
        print("radio_report: %s." % e, file=sys.stderr)
        return 2
    return show(report)


if __name__ == "__main__":
    sys.exit(main())
