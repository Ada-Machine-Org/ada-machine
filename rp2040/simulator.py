# SPDX-License-Identifier: Apache-2.0
"""Runs a demo for the RP2040 in rp2040js 1.4.4, with rp2040/sim.cjs.

RTS_RP2JS is the directory node_modules with rp2040js. "npm ci --ignore-scripts"
in tools/rp2sim of the runtimes gets it."""
import json
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), 'tools'))
import simulators  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))


def run(job):
    if job.spec.get('device') == 'rp2350':
        #  This name is in no PATH: the demo is skipped
        job.program('simulator for an RP2350')
    packages = os.environ.get('RTS_RP2JS', f'{job.runtimes.root}/tools/rp2sim/node_modules')
    if not os.path.isdir(f'{packages}/rp2040js'):
        return {'errors': 'rp2040js is missing: see rp2040/simulator.py'}
    options = {
        'elf': job.elf,
        'console': job.runtimes.console(job.elf),
        'seconds': job.seconds,
        'expect': job.expect,
        'crystal': job.settings['XOSC_Hz'],
        'sensor': os.path.join(os.path.dirname(HERE), 'common/bme280_registers.txt'),
        'input': job.spec.get('input', {}),
    }
    return simulators.program(job, [job.program('node'), f'{HERE}/sim.cjs', packages, json.dumps(options)])
