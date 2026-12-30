"""Runs an image in a simulator and returns what it wrote to the console.

The console is the FIFO of System.Console in memory (the layout of SEGGER RTT).
It is read through the monitor of the simulator, as a debug probe does on a
board, so the image is the one that goes to the board.
"""
import os
import re
import socket
import struct
import subprocess
import tempfile
import time

#  How to run each family. "machine" may depend on the settings.
QEMU = {
    'stm32f4': dict(binary='qemu-system-arm', machine=lambda c: 'netduinoplus2',
                    only=lambda c: c['Device'] in ('stm32f405', 'stm32f407')),
}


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


def run(elf, family, settings, spec, timeout):
    q = QEMU.get(family)
    if q is None or not q['only'](settings):
        return {'skip': 'no simulator for this chip'}
    address = symbol(elf, '_SEGGER_RTT')
    if address is None:
        return {'skip': 'the image has no console'}
    folder = tempfile.mkdtemp(prefix='rts-')
    path = f'{folder}/monitor'
    cmd = [os.environ.get('RTS_QEMU', q['binary']), '-M', q['machine'](settings),
           '-display', 'none', '-serial', 'none',
           '-monitor', f'unix:{path},server,nowait'] + q.get('args', lambda e, c: ['-kernel', e])(elf, settings)
    log = open(f'{elf[:-4]}.qemu.log', 'w')
    process = subprocess.Popen(cmd, stdout=log, stderr=log)
    end = time.time() + timeout
    text = ''
    try:
        monitor = Monitor(path)
        console = Console(monitor.memory, address, q.get('width', 4))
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
    return {'console': text.replace('\r', ''), 'simulator': os.path.basename(cmd[0]) + ' ' + cmd[2]}
