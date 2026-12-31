#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
"""Self-test of radio_report.py, on what the test of the radio chip stores for
simulated chips (Python 3, stdlib only).

Usage:  test_radio_report.py host_test/bin/dump_radio_reports
"""
import os
import subprocess
import sys
import tempfile

TOOL = os.path.join(os.path.dirname(os.path.abspath(__file__)),
                    "radio_report.py")
failures = 0

# file, exit status, what the text has to contain
CASES = [
    ("good", 0, ["Result of run 2", "VERDICT: all good", "part number 80",
                 "26.0000 MHz", "FIFO: 48 bytes", "0 of 144 register",
                 "2483 MHz: locked", "get in through the antenna"]),
    ("no_chip", 1, ["check 1 failed", "Nobody drives SO", "6. receiver",
                    "not run"]),
    ("so_low", 1, ["check 1 failed", "short circuit to GND"]),
    ("so_high", 1, ["check 1 failed", "circuit to the supply"]),
    ("other_chip", 1, ["check 1 failed", "part number 00",
                       "no CC2500"]),
    ("flips", 1, ["check 1 failed", "not reliably"]),
    ("stuck_bit", 1, ["check 2 failed", "bits 00001000",
                      "IOCFG0 is 37 after a reset"]),
    ("fifo", 1, ["check 2 failed", "47 bytes counted"]),
    ("gdo0", 1, ["check 3 failed", "not high 200 times",
                 "frequency not measured"]),
    ("no_crystal", 1, ["check 4 failed", "crystal does not run",
                       "The chip lives"]),
    ("slow_crystal", 1, ["check 4 failed", "25.948", "-199"]),
    ("off_crystal", 0, ["Unusually far off", "all good"]),
    ("no_lock", 1, ["check 5 failed", "2400 MHz: locked",
                    "2483 MHz: NO LOCK"]),
    ("deaf", 1, ["check 6 failed"]),
]


def check(name, ok, detail=""):
    global failures
    print("%s  radio_report.py: %s" % ("PASS" if ok else "FAIL", name))
    if not ok:
        failures += 1
        print(detail)


def run(path):
    p = subprocess.run([sys.executable, TOOL, path], capture_output=True,
                       text=True)
    return p.returncode, p.stdout + p.stderr


with tempfile.TemporaryDirectory() as folder:
    subprocess.run([sys.argv[1], folder], check=True)
    for name, status, texts in CASES:
        got, text = run(os.path.join(folder, name))
        missing = [t for t in texts if t not in text]
        check(name, got == status and not missing and "Traceback" not in text,
              "exit %d, missing %s\n%s" % (got, missing, text))

    with open(os.path.join(folder, "good"), "rb") as f:
        good = f.read()
    for name, data, wanted in [
            ("erased", b"\xff" * 1024, "has not got to its end"),
            ("partial", good[:90] + b"\xff" * 934, "incomplete"),
            ("one wrong bit", good[:60] + bytes([good[60] ^ 1]) + good[61:],
             "incomplete"),
            ("spike 5's binding", b"\xd8" + bytes(1023), "not a result"),
            ("another format", good[:4] + b"\x02" + good[5:],
             "another format"),
            ("cut off", good[:100], "another format")]:
        path = os.path.join(folder, "x")
        with open(path, "wb") as f:
            f.write(data)
        got, text = run(path)
        check(name, got == 2 and wanted in text
              and "Traceback" not in text, text)
    check("no such file", run(os.path.join(folder, "y"))[0] == 2)

print("test_radio_report: " + ("FAILED" if failures else "all checks passed"))
sys.exit(1 if failures else 0)
