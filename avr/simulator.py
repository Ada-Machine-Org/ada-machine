# SPDX-License-Identifier: Apache-2.0
"""Runs a demo for the AVR: sim.c has an ATmega with devices on its buses, and
the class Usart below is for the ATmega4809, which simavr does not have.

Keys of a demo in family.toml, besides those that tools/README.md explains:

    simulator   "simavr": only the program simavr, which finds fewer mistakes
    hertz       the clock of the chip, 16_000_000 by default
    board       what is connected, for sim.c: see there. Usart knows baud0 to
                baud3 and loop0 to loop3
"""
import os
import shutil
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, f"{os.path.dirname(HERE)}/tools")
import simulators  # noqa: E402


def run(job):
    device, hertz = job.settings['Device'], job.spec.get('hertz', 16_000_000)
    if job.spec.get('simulator') == 'simavr':
        return simulators.simavr(job, device, hertz)
    board = job.spec.get('board', {})
    if device == 'atmega4809':
        return run_mega0(job, device, hertz, board)
    image = f'{job.work}/image.bin'
    subprocess.run(['llvm-objcopy', '-O', 'binary', job.elf, image], check=True)
    registers = f'{os.path.dirname(HERE)}/common/bme280_registers.txt'
    return simulators.program(job, [
        build_sim(job), image, device, str(hertz), str(job.seconds), registers,
        *(f'{k}={v}' for k, v in board.items())])


def build_sim(job):
    """Compiles sim.c. HAL_SIMAVR is the directory "simavr" in the sources of
    simavr 1.6, after "make": without it, this looks for an installed library"""
    program, source = f'{job.work}/sim', f'{HERE}/sim.c'
    if root := os.environ.get('HAL_SIMAVR'):
        objects = [d for d in os.listdir(root) if d.startswith('obj-') and
                   os.path.exists(f'{root}/{d}/libsimavr.a')]
        if not objects:
            sys.exit(f'{root} has no libsimavr.a')
        where = [f'-I{root}/sim', source, f'{root}/{objects[0]}/libsimavr.a']
    elif os.path.exists('/usr/include/simavr/sim_avr.h'):
        where = ['-I/usr/include/simavr', source, '-lsimavr']
    else:
        job.program('the library of simavr (see HAL_SIMAVR)')
    subprocess.run([shutil.which('gcc') or job.program('cc'), '-O2', '-Wall', *where,
                    '-lelf', '-lm', '-o', program], check=True)
    return program


class Usart:
    """USARTs of the ATmega4809, without interrupts, and the direction of the
    pin TXD. It is like a timer for avr_sim.py: read and write with an address.
    Written after the data sheet DS40002015B, chapter 22."""

    PINS = {0: (0x400, 0), 1: (0x440, 0), 2: (0x4A0, 0), 3: (0x420, 0)}   # A0 C0 F0 B0

    def __init__(self, cpu, number, hertz, baud, loop):
        self.cpu, self.number, self.hertz, self.baud = cpu, number, hertz, baud
        self.base, (self.port, self.pin) = 0x800 + 0x20 * number, self.PINS[number]
        self.loop, self.errors, self.sent = loop, [], bytearray()
        self.regs = {5: 0, 6: 0, 7: 3, 8: 0, 9: 0}
        self.direction = 0
        self.shift_end = self.buffer_end = 0
        self.arriving, self.lost = [], False
        for a in [*range(self.base, self.base + 16), *range(self.port, self.port + 3)]:
            cpu.io.setdefault(a, []).append(self)

    def error(self, text):
        if len(self.errors) < 20:
            self.errors.append(f'cycle {self.cpu.clock}: USART{self.number} {text}')

    def read(self, address):
        reg = address - self.base
        if address < 0x800:
            return self.direction
        now = self.cpu.clock
        there = [x for x in self.arriving if x[0] <= now]
        if reg == 1:
            return 0x80 * bool(there) | 0x40 * (len(there) > 2)
        if reg == 0:
            if not there:
                self.error('has no byte to read')
                return 0
            if len(there) > 2:          # the buffer has two bytes
                del self.arriving[2:len(there)]
            return self.arriving.pop(0)[1]
        if reg == 4:
            return 0x80 * bool(there) | 0x20 * (now >= self.buffer_end) | 0x40 * (now >= self.shift_end > 0)
        return self.regs.get(reg, 0)

    def write(self, address, value):
        if address < 0x800:
            n = address - self.port
            self.direction = (value, self.direction | value, self.direction & ~value)[n]
            return
        reg, now = address - self.base, self.cpu.clock
        if reg != 2:
            self.regs[reg] = value
            return
        divider = self.regs[8] | self.regs[9] << 8
        if divider < 64:
            return self.error('has a divider below 64')
        real = 64 * self.hertz / (16 * divider)
        if abs(real - self.baud) > 0.02 * self.baud:
            self.error(f'has {real:.0f} baud, not {self.baud}')
        if not self.regs[6] & 0x40:
            self.error('sends, but is not switched on')
        if self.regs[7] != 3:
            self.error('has not 8 bits, no parity, one stop bit')
        if not self.direction >> self.pin & 1:
            self.error('sends, but TXD is an input')
        if now < self.buffer_end:
            self.error('gets a byte, but TXDATA is not empty')
        if now < self.shift_end:
            self.buffer_end = self.shift_end
        self.shift_end = max(now, self.shift_end) + 10 * 16 * divider // 64
        self.sent.append(value)
        if self.loop and self.regs[6] & 0x80:
            self.arriving.append((self.shift_end, value))


def run_mega0(job, device, hertz, board):
    import avr_sim                  # of the runtimes: runtimes.py has its path
    cpu = avr_sim.Avr(device, job.elf)
    usarts = [Usart(cpu, n, hertz, board.get(f'baud{n}', 38400), board.get(f'loop{n}')) for n in range(4)]
    errors = ''
    try:
        cpu.run(int(job.seconds * hertz))
    except avr_sim.Stop as e:
        errors = f'the processor stopped: {e}\n'
    result = {f'uart{u.number}': u.sent.decode('latin-1').replace('\r', '') for u in usarts if not u.loop}
    result['errors'] = errors + ''.join(f'{e}\n' for u in usarts for e in u.errors)
    return result
