"""Runs an image in a simulator and returns what it wrote to the console.

The console is the FIFO of System.Console in memory (the layout of SEGGER RTT).
It is read through the monitor of the simulator, as a debug probe does on a
board, so the image is the one that goes to the board.

The table [simulator] of families/<family>.toml says how to run an image:

    kind      "qemu" (default) or "renode"
    binary    the program; the environment variable RTS_<KIND> replaces it
    machine   argument of -M; for Renode a file of tools/renode/, without .repl
    args      more arguments; {elf} is the image, {entry} the address where it
              starts, {flash} the file of the next key. Default: -kernel {elf}
    flash     a program of this directory with its arguments, which makes the
              contents of the flash, {flash}, from {elf}
    pointer   bytes of an address, default 4
    chip, mhz for run_rp2: "rp2040" or "rp2350", and clk_sys without a setting
    only      settings for which the simulator is true to the chip, for example
              { Device = ["stm32f405", "stm32f407"] }; else the test is skipped
    by        a setting that chooses between simulators: for by = "Device" and
              Device = x, the keys of the table [simulator.x] count as well

and only for Renode:

    models    a C# file of tools/renode/ with peripherals of our own. A line
              "MODEL ERROR" in the log means that the program did what the chip
              does not allow; the test then fails.
    commands  for the monitor, after the image has been loaded
    final     for the monitor, at the end: command = regular expression that
              the answer has to match; {NAME} stands for the value of a setting
    machine   can depend on a setting: { from = NAME, table = { value = ... } }
"""
import json
import os
import re
import shutil
import socket
import struct
import subprocess
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))


def symbol(elf, name):
    out = subprocess.run(['llvm-nm', elf], capture_output=True, text=True, check=True).stdout
    for line in out.splitlines():
        part = line.split()
        if len(part) == 3 and part[2] == name:
            return int(part[0], 16)
    return None


def entry(elf):
    out = subprocess.run(['llvm-readelf', '-h', elf], capture_output=True, text=True, check=True).stdout
    return re.search(r'Entry point address:\s+(0x[0-9a-f]+)', out)[1]


class Monitor:
    """The human monitor of QEMU on a socket"""

    def __init__(self, path):
        self.sock = socket.socket(socket.AF_UNIX)
        for _ in range(100):
            try:
                self.sock.connect(path)
                break
            except OSError:
                time.sleep(0.05)
        self.read()

    def read(self):
        data = b''
        while not data.endswith(b'(qemu) '):
            part = self.sock.recv(65536)
            if not part:
                raise EOFError
            data += part
        return data.decode(errors='replace')

    def command(self, text):
        self.sock.sendall(text.encode() + b'\n')
        return self.read()

    def memory(self, address, size, space='x'):
        """Bytes of the memory. "x" is what the processor sees, "xp" physical."""
        words = (size + 3) // 4
        text = self.command(f'{space} /{words}xw {address:#x}')
        values = []
        for line in text.splitlines():
            m = re.match(r'^[0-9a-fx]+: (.*)$', line.strip())
            if m:
                values += [int(x, 16) for x in m[1].split()]
        return struct.pack(f'<{len(values)}I', *values)[:size]


class Console:
    """Reads the up buffer of the control block, in steps"""

    def __init__(self, memory, address, width=4):
        self.memory, self.address, self.width = memory, address, width
        self.text = b''
        self.read_offset = 0

    def poll(self):
        w = self.width
        head = self.memory(self.address, 24 + 6 * w)
        if head[:10] != b'SEGGER RTT':
            return
        #  id (16), number of up and down buffers (4 + 4), then for each:
        #  name, buffer, size, write offset, read offset, flags
        code = '<QQIII' if w == 8 else '<IIIII'
        _, buffer, size, wr, _ = struct.unpack(code, head[24:24 + 2 * w + 12])
        if wr == self.read_offset or not size:
            return
        data = self.memory(buffer, size)
        if wr > self.read_offset:
            self.text += data[self.read_offset:wr]
        else:
            self.text += data[self.read_offset:] + data[:wr]
        self.read_offset = wr


def run(elf, simulator, settings, spec, timeout):
    """-> {"console": text, "simulator": name} or {"skip": reason}"""
    if not simulator:
        return {'skip': 'no simulator for this chip'}
    if 'by' in simulator:
        simulator = {**simulator, **simulator.get(str(settings[simulator['by']]), {})}
    for name, values in simulator.get('only', {}).items():
        if settings[name] not in values:
            return {'skip': f'no simulator for {name}={settings[name]}'}
    if symbol(elf, '_SEGGER_RTT') is None:
        return {'skip': 'the image has no console'}
    kind = simulator.get('kind', 'qemu')
    return globals()[f'run_{kind}'](elf, simulator, settings, spec, timeout)


class Renode:
    """The monitor of Renode on a socket. Time passes only in "step", so a test
    gives the same result on a slow and on a fast computer."""

    def __init__(self, port):
        for _ in range(300):
            try:
                self.sock = socket.create_connection(('127.0.0.1', port), timeout=120)
                break
            except OSError:
                time.sleep(0.1)
        self.count = 0
        self.command('')

    def command(self, text):
        self.count += 1
        end = f'@{self.count}@'
        self.sock.sendall(f'{text}\necho "{end}"\n'.encode())
        data = b''
        #  The monitor repeats what it gets; there the mark is in quotes
        while f'\n{end}'.encode() not in data.replace(b'\r', b''):
            part = self.sock.recv(65536)
            if not part:
                raise EOFError
            data += part
        answer = data.decode(errors='replace').replace('\r', '')
        if 'There was an error executing' in answer:
            raise RuntimeError(answer)
        return answer

    def step(self, seconds):
        self.command(f'emulation RunFor "{seconds}"')

    def memory(self, address, size):
        #  "sysbus ReadBytes" once more in the echo, with other brackets
        text = self.command(f'sysbus ReadBytes {address:#x} {size}')
        text = text[text.index('['):text.rindex(']')]
        return bytes(int(x, 16) for x in re.findall(r'0x([0-9A-Fa-f]{2})\b', text))


def run_renode(elf, simulator, settings, spec, timeout):
    """timeout is in seconds of the simulated chip"""
    with socket.socket() as s:
        s.bind(('127.0.0.1', 0))
        port = s.getsockname()[1]
    name = simulator['machine']
    if isinstance(name, dict):
        name = name['table'][settings[name['from']]]
    machine = f'{os.path.dirname(os.path.abspath(__file__))}/renode/{name}.repl'
    cmd = [os.environ.get('RTS_RENODE', 'renode'), '--plain', '--disable-gui', '--port', str(port)]
    log = open(f'{elf[:-4]}.simulator.log', 'w')
    process = subprocess.Popen(cmd, stdout=log, stderr=log, stdin=subprocess.DEVNULL)
    text = ''
    try:
        renode = Renode(port)
        if 'models' in simulator:
            renode.command(f'include @{os.path.dirname(machine)}/{simulator["models"]}')
        for c in ('mach create "chip"', f'machine LoadPlatformDescription @{machine}',
                  f'sysbus LoadELF @{elf}', *simulator.get('commands', [])):
            renode.command(c)
        console = Console(renode.memory, symbol(elf, '_SEGGER_RTT'))
        renode.command('emulation SetAdvanceImmediately true')    # not in real time
        if timeout > 1000:
            renode.command('emulation SetGlobalQuantum "0.1"')    # many times faster while all sleep
        passed, step = 0, max(0.1, timeout / 500)
        while passed < timeout:
            renode.step(step)
            passed += step
            console.poll()
            text = console.text.decode('latin-1')
            if re.search(spec.get('end', r'^(DONE|FAILED)'), text, re.M):
                break
        if 'DONE' not in text:
            text += '\n[pc at the end] ' + renode.command('cpu PC').split('\n')[-3] + '\n'
        for command, pattern in simulator.get('final', {}).items():
            pattern = re.sub(r'\{(\w+)\}', lambda m: str(settings[m[1]]), pattern)
            answer = renode.command(command)
            if not re.search(pattern, answer):
                text += f'\nFAILED {command}: {answer.strip()}\n[not {pattern}]\n'
    except (EOFError, OSError, RuntimeError, ValueError) as e:
        text += f'\n[the simulator stopped] {e}\n'
    finally:
        process.terminate()
        process.wait()
    with open(f'{elf[:-4]}.simulator.log', errors='replace') as f:
        errors = [x.strip() for x in f if 'MODEL ERROR' in x]
    if errors:
        text += '\nFAILED\n' + '\n'.join(errors[:20]) + '\n'
    return {'console': text.replace('\r', ''), 'simulator': f'Renode {name}'}


def run_qemu(elf, simulator, settings, spec, timeout):
    path = tempfile.mkdtemp(prefix='rts-') + '/monitor'
    words = {'{elf}': elf, '{entry}': entry(elf), '{flash}': f'{elf[:-4]}.flash.bin'}

    def expand(args):
        return [re.sub(r'\{\w+\}', lambda m: words[m[0]], a) for a in args]

    if 'flash' in simulator:
        tool = expand(simulator['flash'])
        subprocess.run([sys.executable, f'{HERE}/{tool[0]}'] + tool[1:], check=True)
    args = expand(simulator.get('args', ['-kernel', '{elf}']))
    cmd = [os.environ.get('RTS_QEMU', simulator['binary']), '-M', simulator['machine'],
           '-display', 'none', '-serial', 'none', '-monitor', f'unix:{path},server,nowait'] + args
    log = open(f'{elf[:-4]}.simulator.log', 'w')
    process = subprocess.Popen(cmd, stdout=log, stderr=log)
    end = time.time() + timeout
    text = ''
    try:
        monitor = Monitor(path)
        console = Console(monitor.memory, symbol(elf, '_SEGGER_RTT'), simulator.get('pointer', 4))
        while time.time() < end:
            console.poll()
            text = console.text.decode('latin-1')
            if re.search(spec.get('end', r'^(DONE|FAILED)'), text, re.M):
                break
            time.sleep(0.1)
        registers = monitor.command('info registers')
        registers = re.sub(r'\x1b\[[A-Z]', '', registers)[-2000:]
        registers = '\n'.join(x for x in registers.splitlines() if re.match(r'^(R\d|XPSR|.?pc|PC=|A\d|PS=|EPC1|EXC|.?x\d|mcause|mepc)', x.strip()))
        text += '' if 'DONE' in text else '\n[registers at the end]\n' + registers + '\n'
    except (EOFError, OSError):
        text += '\n[the simulator stopped]\n'
    finally:
        process.terminate()
        process.wait()
    return {'console': text.replace('\r', ''), 'simulator': os.path.basename(cmd[0]) + ' ' + simulator['machine']}


def run_rp2(elf, simulator, settings, spec, timeout):
    """rp2040js or rp2350js; "npm ci --ignore-scripts" in tools/rp2sim gets them"""
    here = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'rp2sim')
    packages = os.environ.get('RTS_RP2JS', f'{here}/node_modules')
    chip = simulator['chip']
    if not shutil.which('node') or not os.path.isdir(f'{packages}/{chip}js'):
        return {'skip': f'node or {chip}js is missing: see tools/rp2sim'}
    end = spec.get('end', r'^(DONE|FAILED)')
    try:     # "timeout" is simulated time, which may pass faster or slower
        r = subprocess.run(['node', f'{here}/run.cjs', packages, chip, elf, str(timeout), end,
                            str(settings['XOSC_Hz'] / 1e6)], capture_output=True, text=True, timeout=90)
    except subprocess.TimeoutExpired:
        return {'console': 'FAILED simulator: no end after 90 s', 'simulator': f'{chip}js'}
    with open(f'{elf[:-4]}.simulator.log', 'w') as f:
        f.write(r.stdout + r.stderr)
    if r.returncode:
        return {'console': f'FAILED simulator\n{r.stderr}', 'simulator': f'{chip}js'}
    result = json.loads(r.stdout)
    text, clocks = result['console'], result['clocks']
    wanted = {'sys': settings['SYSCLK_MHz'] or simulator['mhz'], 'timer': 1, 'usb': 48, 'adc': 48}
    wanted['peri'] = wanted['sys']
    problems = [f'clk_{k} is {clocks[k]} MHz, not {v}' for k, v in wanted.items()
                if abs(clocks[k] - v) > 1e-6]
    problems += result['errors'] + ([result['stopped']] if result['stopped'] else [])
    if 'DONE' not in text:
        text += f'\n[stopped at {result["pc"]} after {result["nanos"] / 1e6} ms]\n'
    if problems:
        text += '\n' + ''.join(f'FAILED simulator: {x}\n' for x in problems)
    return {'console': text, 'simulator': f'{chip}js, clk_sys {clocks["sys"]} MHz'}
