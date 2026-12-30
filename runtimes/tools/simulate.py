"""Runs an image in a simulator and returns what it wrote to the console.

The console is the FIFO of System.Console in memory (the layout of SEGGER RTT).
It is read through the monitor of the simulator, as a debug probe does on a
board, so the image is the one that goes to the board.

The table [simulator] of families/<family>.toml says how to run an image:

    kind      which run_<kind> below; default "qemu"
    binary    the program; the environment variable RTS_<KIND> replaces it
    machine   argument of -M
    args      more arguments; {elf} is the image. Default: -kernel {elf}
    pointer   bytes of an address, default 4
    only      settings for which the simulator is true to the chip, for example
              { Device = ["stm32f405", "stm32f407"] }; else the test is skipped
"""
import os
import re
import socket
import struct
import subprocess
import tempfile
import time

def symbol(elf, name):
    out = subprocess.run(['llvm-nm', elf], capture_output=True, text=True, check=True).stdout
    for line in out.splitlines():
        part = line.split()
        if len(part) == 3 and part[2] == name:
            return int(part[0], 16)
    return None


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
    for name, values in simulator.get('only', {}).items():
        if settings[name] not in values:
            return {'skip': f'no simulator for {name}={settings[name]}'}
    if symbol(elf, '_SEGGER_RTT') is None:
        return {'skip': 'the image has no console'}
    kind = simulator.get('kind', 'qemu')
    return globals()[f'run_{kind}'](elf, simulator, settings, spec, timeout)


def run_qemu(elf, simulator, settings, spec, timeout):
    path = tempfile.mkdtemp(prefix='rts-') + '/monitor'
    args = [a.replace('{elf}', elf) for a in simulator.get('args', ['-kernel', '{elf}'])]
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
        registers = '\n'.join(x for x in registers.splitlines() if re.match(r'^(R\d|XPSR|.?pc|.?x\d|mcause|mepc)', x.strip()))
        text += '' if 'DONE' in text else '\n[registers at the end]\n' + registers + '\n'
    except (EOFError, OSError):
        text += '\n[the simulator stopped]\n'
    finally:
        process.terminate()
        process.wait()
    return {'console': text.replace('\r', ''), 'simulator': os.path.basename(cmd[0]) + ' ' + simulator['machine']}
