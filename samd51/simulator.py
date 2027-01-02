# SPDX-License-Identifier: Apache-2.0
"""Runs a demo for the SAMD51 or the SAMD21 in Renode, with the models in
renode/: uart3 is what SERCOM3 sends, and settings1 to settings3 are what the
program has set for SERCOM1 to SERCOM3.

Keys of a demo, besides those in tools/README.md:

    input = TEXT   what the UART receives, one byte after the other from 20 ms on
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
COMMON = f'{os.path.dirname(HERE)}/common'
sys.path.insert(0, f"{os.path.dirname(HERE)}/tools")
import simulators  # noqa: E402


def send(text):
    """-> a function that sends one byte in each step"""
    left = list(text.encode())

    def step(time):
        if time >= 0.02 and left:
            return f'sysbus.sercom3 WriteChar {left.pop(0)}'
    return step


def run(job):
    series = job.settings['Device'][:6]
    return simulators.renode(
        job, f'{HERE}/renode/{series}.repl',
        commands=[*(f'sysbus.sercom{n} LoadSensor @{COMMON}/bme280_registers.txt' for n in (1, 2)),
                  send(job.spec.get('input', ''))],
        models=[f'{HERE}/renode/{x}.cs' for x in (series, 'port_dmac', 'sercom')],
        uarts={'uart3': 'sysbus.sercom3'},
        final={f'settings{n}': f'sysbus.sercom{n} Report' for n in (1, 2, 3)})
