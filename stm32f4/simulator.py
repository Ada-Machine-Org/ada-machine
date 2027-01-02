# SPDX-License-Identifier: Apache-2.0
"""Runs a demo for the STM32F4 in Renode, which has an STM32F407. The STM32F446
runs there too: all that the demos use is the same.

Each demo runs twice, if it can: with the peripherals of Renode, and with those
in models/strict.cs, which notice more mistakes. Keys of a demo, besides those
in tools/README.md:

    strict = true       with the strict models
    mips = 1000         how many million instructions the processor does in a
                        second. Without it, Renode takes 100
    input.NAME = TEXT   what the UART NAME receives after 20 ms
"""
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, f"{os.path.dirname(HERE)}/tools")
import simulators  # noqa: E402

PLATFORM = 'platforms/cpus/stm32f4.repl'
UARTS = {'uart2': 'sysbus.usart2'}
SENSOR = f'{os.path.dirname(HERE)}/common/bme280_registers.txt'


def send(name, text):
    """-> a function that sends one byte in each step"""
    bytes_left = list(text.encode())

    def step(time):
        if time >= 0.02 and bytes_left:
            return f'{UARTS[name]} WriteChar {bytes_left.pop(0)}'
    return step


def strict_platform(job):
    """The platform of Renode with the peripherals of models/strict.repl"""
    installed = os.path.dirname(os.path.realpath(job.program('renode')))
    old = open(f'{installed}/{PLATFORM}').read()
    new = open(f'{HERE}/models/strict.repl').read()
    for name in re.search(r'^// replaces (.*)', new, re.M)[1].split():
        old, n = re.subn(rf'^{name}:.*\n(?:[ \t]+.*\n)*', '', old, flags=re.M)
        if n != 1:
            raise ValueError(f'{PLATFORM} has {n} times {name}')
    path = f'{job.work}/strict.repl'
    with open(path, 'w') as f:
        f.write(old + '\n' + new)
    return path


def run(job):
    commands = [send(name, text) for name, text in job.spec.get('input', {}).items()]
    if 'mips' in job.spec:
        commands.append(f'cpu PerformanceInMips {job.spec["mips"]}')
    if job.spec.get('strict'):
        commands += [f'sysbus.i2c1 LoadSensor @{SENSOR}', f'sysbus.spi1 LoadSensor @{SENSOR}']
        return simulators.renode(job, strict_platform(job), commands, uarts=UARTS,
                                 models=[f'{HERE}/models/strict.cs'])
    commands += ['machine LoadPlatformDescriptionFromString "sensor: I2C.BME280 @ i2c1 0x76"',
                 'sysbus.i2c1.sensor Temperature 25', 'sysbus.i2c1.sensor Humidity 60',
                 'sysbus.i2c1.sensor Pressure 1000']
    return simulators.renode(job, f'renode:{PLATFORM}', commands, uarts=UARTS)
