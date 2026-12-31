#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
"""Build a crate's GPR project with GNAT-LLVM instead of GCC.

    gnat_llvm.py build CRATE_DIR [-X NAME=VALUE]... [-v]
    gnat_llvm.py fetch          only get the compiler

The .gpr files stay the one description of a program: gprinspect evaluates them
(scenario variables included) and this script does what gprbuild would do next.
It compiles the closure of the main unit, binds it and links it, to the same
bin/ path gprbuild uses, so simulators and flashing tools need no change. A
project without a main is compiled only.

Compiler: the WebAssembly build of GNAT-LLVM that the web IDE ships
(github.com/Ada-Machine-Org/ada-web-ide, compiler/), pinned below by commit and
checksum and run in Node. It is used rather than the native packages because it
runs on every host (those are for Linux only) and carries the corrections AVR
needs: interrupt handlers and arrays of run-time size are compiled wrongly
without them.

Still from the GNU toolchain that Alire selects for the crate: the assembler for
the runtime's start-up files, libgcc, the C library, and size.
"""
import argparse
import concurrent.futures as cf
import fcntl
import gzip
import hashlib
import json
import os
import re
import shutil
import subprocess as sp
import sys
import threading
import time
import urllib.request

COMMIT = 'd2f4c74424d4de42e62c29e1f8a2a2042cc80d73'      # GNAT-LLVM 16.1.5, LLVM 21.1.4
URL = f'https://raw.githubusercontent.com/Ada-Machine-Org/ada-web-ide/{COMMIT}/compiler/'
SHA256 = {
    'gnat1.wasm': 'd9b2560104b0461346a294eef27a2496b792c18f040b8ebc9504c46c9e50f521',      # of the .gz
    'gnatbind.wasm': '14918eddc077ebf8f694b70d318a998c462ec4a6a032d57d758f9d819a115a1a',
}
HERE = os.path.dirname(os.path.abspath(__file__))

# GCC's -mcpu or -mmcu, or the end of the runtime's name -> the GNU tools' prefix and GNAT-LLVM's switches.
# A core that is not listed is an error, not a guess.
CORES = {
    'cortex-m0plus': ('arm-eabi-', '--target=thumbv6m-none-eabi', '-mcpu=cortex-m0plus', '-matomics-32'),
    'cortex-m4': ('arm-eabi-', '--target=thumbv7em-none-eabihf', '-mcpu=cortex-m4'),
    'atmega328p': ('avr-', '--target=avr', '-mcpu=atmega328p'),
    'rv32imac': ('riscv64-elf-', '--target=riscv32-unknown-none-elf', '-mcpu=generic-rv32', '-mm', '-ma', '-mc'),
}
# Flash size, start and size of the RAM: avr-gcc keeps these in its device specs, lld wants them in the script.
AVR_MEMORY = {'atmega328p': ('32K', '0x800100', '2K')}


def die(text):
    sys.exit(f'gnat_llvm: {text}')


def compiler():
    """The directory with the unpacked compiler; downloads it on first use."""
    cache = os.environ.get('XDG_CACHE_HOME') or os.path.expanduser('~/.cache')
    home = os.path.join(cache, 'ada-machine', f'gnat-llvm-{COMMIT[:12]}')
    os.makedirs(home, exist_ok=True)
    local = os.environ.get('GNAT_LLVM_WASM')              # a directory with the .wasm.gz files, for offline use
    for name, want in SHA256.items():
        path = os.path.join(home, name)
        if os.path.exists(path):
            continue
        if local:
            with open(os.path.join(local, name + '.gz'), 'rb') as f:
                data = f.read()
        else:
            print(f'gnat_llvm: downloading {URL}{name}.gz')
            with urllib.request.urlopen(f'{URL}{name}.gz', timeout=60) as r:
                data = r.read()
        got = hashlib.sha256(data).hexdigest()
        if got != want:
            die(f'{name}.gz has checksum {got}, expected {want}')
        part = f'{path}.{os.getpid()}'
        with open(part, 'wb') as f:
            f.write(gzip.decompress(data))
        os.replace(part, path)                            # whole or not at all, also with several builds at once
    return home


def alr(crate, *command):
    p = sp.run([*os.environ.get('ALR', 'alr').split(), '-n', '-C', crate, *command], capture_output=True, text=True)
    if p.returncode:
        die(f'alr {" ".join(command)} in {crate}:\n{p.stdout[-2000:]}{p.stderr[-2000:]}')
    return p.stdout


def true_case(path):
    """gprinspect prints some names in lower case where the file system ignores case; the compiler does not."""
    out = '/'
    for part in os.path.normpath(path).split('/')[1:]:
        try:
            names = os.listdir(out)
        except OSError:
            names = []
        out = os.path.join(out, part if part in names else next((n for n in names if n.lower() == part.lower()), part))
    return out


class Tools:
    """The compiler, binder and linker: a Node process that takes jobs (gnat_llvm_server.mjs)."""

    def __init__(self, home):
        node = shutil.which('node') or die('Node 22 or later is needed to run the compiler')
        self.count = os.cpu_count() or 4
        self.process = sp.Popen([node, '--no-warnings', f'{HERE}/gnat_llvm_server.mjs', home, str(self.count)],
                                stdin=sp.PIPE, stdout=sp.PIPE, text=True)
        self.lock, self.jobs = threading.Lock(), {}
        threading.Thread(target=self.answers, daemon=True).start()

    def answers(self):
        for line in self.process.stdout:
            r = json.loads(line)
            self.jobs.pop(r['id']).set_result((r['code'], r['out']))
        for job in list(self.jobs.values()):              # the process is gone: nobody will answer these
            job.set_exception(RuntimeError('the compiler process ended'))

    def run(self, tool, args, cwd):
        job = cf.Future()
        with self.lock:
            self.jobs[id(job)] = job
            self.process.stdin.write(json.dumps({'id': id(job), 'tool': tool, 'args': args, 'cwd': cwd}) + '\n')
            self.process.stdin.flush()
        return job.result()


class Project:
    """What gprinspect says about one project."""

    def __init__(self, data):
        self.dir = data['project']['directory']
        self.name = data['project']['name'].lower()
        self.kind = data['project']['kind']
        self.values = {}
        for package, attributes in [('', data.get('attributes', []))] + \
                [(k['name'].lower(), k.get('attributes', [])) for k in data.get('packages', [])]:
            for a in attributes:
                self.values[package, a['name'].lower(), a.get('index', '').lower()] = a.get('values', a.get('value'))

    def get(self, name, index='', package='', default=None):
        return self.values.get((package.lower(), name.lower(), index.lower()), default)

    def path(self, p):
        return os.path.normpath(os.path.join(self.dir, p))

    def source_dirs(self):
        return [] if self.kind == 'abstract' else [self.path(d) for d in self.get('Source_Dirs', default=['.'])]


class Build:
    def __init__(self, crate, externals, verbose):
        self.crate, self.verbose = os.path.abspath(crate), verbose
        self.home = compiler()
        self.tools = Tools(self.home)
        name = os.path.basename(self.crate)
        with open(f'{os.path.dirname(self.crate)}/.gnat_llvm.lock', 'w') as lock:   # Alire writes into the pinned crates
            fcntl.flock(lock, fcntl.LOCK_EX)
            alr(self.crate, 'build', '--stop-after=generation')                   # config/ and the runtime's sources
        out = alr(self.crate, 'exec', '--', 'gprinspect', '-P', f'{name}.gpr', '-r', '--display=json-compact',
                  '--attributes', '--packages', *(f'-X{x}' for x in externals))
        tree = json.loads(out[out.index('{'):])
        self.projects = [Project(p) for p in tree['projects']]
        self.main = next(p for p in self.projects if p.name == name.lower())
        m = self.main

        # ---- target ----
        self.runtime = true_case(m.get('Runtime_Dir', 'Ada'))
        self.machine = [s for s in m.get('Global_Compilation_Switches', 'Ada', 'Builder', []) if s.startswith('-mmcu=')]
        if os.path.exists(f'{self.runtime}/runtime.xml'):
            with open(f'{self.runtime}/runtime.xml') as f:
                self.machine = list(dict.fromkeys(re.findall(r'"(-m[^"]+)"', f.read())))
        core = next((s.split('=')[1] for s in self.machine if re.match(r'-m(cpu|mcu)=', s)), self.runtime.split('-')[-1])
        if core not in CORES:
            die(f'no GNAT-LLVM switches known for core {core} ({name})')
        if core == 'cortex-m4' and '-mfloat-abi=hard' not in self.machine:
            die('Cortex-M4 without the hard-float ABI is not supported')
        prefix, *self.target = CORES[core]
        self.core, self.avr = core, core in AVR_MEMORY
        self.gcc = alr(self.crate, 'exec', '--', 'which', f'{prefix}gcc').strip().splitlines()[-1]
        self.rts = next((p for p in self.projects if os.path.normpath(p.dir) == self.runtime and p.kind != 'abstract'), None)

        # ---- sources ----
        if self.rts:
            rts_dirs = self.rts.source_dirs()
        else:                                                                     # a runtime that is not a project
            with open(os.path.join(self.runtime, 'ada_source_path')) as f:
                rts_dirs = [os.path.normpath(os.path.join(self.runtime, d)) for d in f.read().split()]
        self.rts_dirs = [d for d in rts_dirs if os.path.isdir(d)]
        self.owner, app_dirs = {}, []
        for p in [m] + [p for p in self.projects if p not in (m, self.rts)]:
            for d in p.source_dirs():
                if d in app_dirs or not os.path.isdir(d):
                    continue
                app_dirs.append(d)
                for f in os.listdir(d):
                    if f.endswith(('.ads', '.adb')) and f not in self.owner:
                        self.owner[f] = (d, p)
        self.rts_files = {}
        for d in self.rts_dirs:
            for f in os.listdir(d):
                if f.endswith(('.ads', '.adb')):
                    self.rts_files.setdefault(f, d)
        self.include = ['-nostdinc'] + ['-I' + d for d in app_dirs + self.rts_dirs]
        self.adc = [f'-gnatec={self.runtime}/gnat.adc'] if os.path.exists(f'{self.runtime}/gnat.adc') else []

        self.obj = m.path(m.get('Object_Dir', default='obj')) + '/llvm'
        shutil.rmtree(self.obj, ignore_errors=True)
        os.makedirs(self.obj)

    # ---- tools ----
    def tool(self, name, args, cwd=None):
        return self.tools.run(name, args, cwd or self.obj)

    def must(self, name, args):
        code, out = self.tool(name, args)
        if code or self.verbose:
            print(out, end='')
        if code:
            die(f'{name} failed ({code}): {" ".join(args)[-600:]}')

    def gnu(self, tool, *args):
        p = sp.run([f'{self.gcc[:-3]}{tool}', *args], cwd=self.obj, capture_output=True, text=True)
        if p.returncode:
            die(f'{tool} {" ".join(args)}:\n{p.stderr}')
        return p.stdout.strip()

    @staticmethod
    def switches(gcc):
        """GCC's switches that mean something to GNAT-LLVM. Optimisation is set by the caller."""
        return [s for s in gcc if s.startswith('-gnat') and s not in ('-gnatA', '-gnaty-d') and not s.startswith(('-gnatet', '-gnatec'))]

    def compile(self, path, flags, cwd=None):
        # Bitcode, not machine code: ld.lld generates the code for the whole program at once.
        return self.tool('gnat1', self.target + ['-c', '-emit-llvm'] + flags + self.include + [path], cwd)

    # ---- steps ----
    def build_runtime(self, pool):
        """Compile the runtime's units; kept until its sources, the switches or the compiler change."""
        flags = self.switches(self.rts.get('Default_Switches', 'Ada', 'Compiler', [])) + \
            ['-Os' if self.avr else '-O2', '-gnatg', '-gnatyN', '-gnatws'] + self.adc
        units = [f for f in sorted(self.rts_files) if f.endswith('.adb') or f[:-1] + 'b' not in self.rts_files]
        h = hashlib.sha256(repr((COMMIT, self.target, flags, self.include[:1])).encode())
        for f in sorted(self.rts_files):
            with open(os.path.join(self.rts_files[f], f), 'rb') as s:
                h.update(f.encode() + s.read())
        home = os.path.join(os.path.dirname(self.home), 'runtimes', f'{self.core}-{h.hexdigest()[:16]}')
        if not os.path.isdir(home):
            part = f'{home}.{os.getpid()}'
            os.makedirs(part)
            include, self.include = self.include, ['-nostdinc'] + ['-I' + d for d in self.rts_dirs]
            for f, (code, out) in zip(units, pool.map(
                    lambda f: self.compile(os.path.join(self.rts_files[f], f), flags, part), units)):
                if code and '(subunit)' not in out:
                    print(f'  runtime unit not compiled: {f}: {(out.strip().splitlines() or ["?"])[0]}')
            self.include = include
            try:
                os.replace(part, home)
            except OSError:                                                       # another build was faster
                shutil.rmtree(part)
        return [os.path.join(home, f) for f in sorted(os.listdir(home)) if f.endswith(('.o', '.bc'))]

    def closure(self, pool, start):
        glob = self.switches(self.main.get('Global_Compilation_Switches', 'Ada', 'Builder', []))
        done, todo = set(), set(start)
        while todo:
            def one(f):
                d, p = self.owner[f]
                own = p.get('Switches', f, 'Compiler') or p.get('Default_Switches', 'Ada', 'Compiler', [])
                return f, *self.compile(os.path.join(d, f), glob + self.switches(own) + ['-Os'] + self.adc)
            found, failed = set(), False
            for f, code, out in pool.map(one, sorted(todo)):
                if code or self.verbose:
                    print(out, end='')
                failed |= bool(code)
                if not code:
                    with open(f'{self.obj}/{f[:-4]}.ali', errors='replace') as ali:
                        for used in re.findall(r'^[WZ] \S+\s+(\S+\.ad[sb])\s', ali.read(), re.M):
                            body = used[:-1] + 'b'
                            used = body if body in self.owner else used
                            if used in self.owner:
                                found.add(used)
            if failed:
                die('compilation failed')
            done |= todo
            todo = found - done
        return sorted(done)

    def assemble(self):
        """The start-up code of the runtime and of the program: the compiler has no assembler for files."""
        skip, objects = self.rts.get('Excluded_Source_Files', default=[]), []
        dirs = [d for p in (self.rts, self.main) for d in p.source_dirs() if os.path.isdir(d)]
        for d in dirs:
            for f in sorted(os.listdir(d)):
                if f.endswith('.S') and f not in skip:
                    self.gnu('gcc', *self.machine, '-c', '-x', 'assembler-with-cpp', *(f'-I{i}' for i in dirs),
                             f'{d}/{f}', '-o', f'asm_{f[:-2]}.o')
                    objects.append(f'asm_{f[:-2]}.o')
        return objects

    def gnu_file(self, name):
        path = self.gnu('gcc', *self.machine, '-print-libgcc-file-name' if name == 'libgcc.a' else f'-print-file-name={name}')
        if not self.avr:
            return path
        self.gnu('objcopy', '-g', path, name)             # lld lacks relocations that avr-gcc's debug sections use
        return name

    def avr_script(self):
        """avr-gcc's own linker script, in the dialect lld reads."""
        flash, ram, ram_size = AVR_MEMORY[self.core]
        # What a project says about its part of the flash, as it would to avr-gcc: boot loaders and what they start.
        start = '0'
        for s in self.main.get('Switches', 'Ada', 'Linker', []):
            m = re.fullmatch(r'-Wl,--defsym=__TEXT_REGION_(ORIGIN|LENGTH)__=(\w+)', s)
            if m and m[1] == 'ORIGIN':
                start = m[2]
            elif m:
                flash = m[2]
        arch = os.path.basename(os.path.dirname(self.gnu('gcc', *self.machine, '-print-libgcc-file-name')))
        root = os.path.dirname(os.path.dirname(self.gcc))
        with open(f'{root}/avr/lib/ldscripts/{arch}.x') as f:
            text = f.read()
        for old, new in (
                ('ORIGIN = __TEXT_REGION_ORIGIN__, LENGTH = __TEXT_REGION_LENGTH__', f'ORIGIN = {start}, LENGTH = {flash}'),
                ('ORIGIN = __DATA_REGION_ORIGIN__, LENGTH = __DATA_REGION_LENGTH__', f'ORIGIN = {ram}, LENGTH = {ram_size}'),
                ('_etext = . ;', '. = ALIGN(16); _etext = . ;')):      # .data's load address then needs no padding
            if old not in text:
                die(f'{arch}.x is not the linker script this was written for (no "{old}")')
            text = text.replace(old, new, 1)
        text = re.sub(r'SORT\(\*\)\((\.[cd]tors)\)', r'*(SORT(\1))', text)
        with open(f'{self.obj}/{arch}.ld', 'w') as f:
            f.write(text)
        return f'{arch}.ld'

    def link(self, units, runtime, exe):
        args = ['--gc-sections', '-Map=main.map', '--lto-O2', f'-plugin-opt=mcpu={self.target[1].split("=")[1]}',
                # GNAT-LLVM numbers alias tags anew in every unit; compared across units they lose stores.
                '-mllvm', '-enable-tbaa=false']
        objects = [f'{u[:-4]}{self.suffix}' for u in units] + [f'b__main{self.suffix}'] + self.assemble()
        if self.avr:
            # LLVM 21 leaves a product in r0, where MUL puts it, and then uses r0 to save SREG while it reaches a
            # variable more than 63 bytes up the stack. "X mod 5" gave garbage. Costs about 4 % of flash.
            args += ['-mllvm', '-join-liveintervals=false']
            args += ['-T', self.avr_script()]
            if '-nostartfiles' not in self.main.get('Switches', 'Ada', 'Linker', []):
                objects.insert(0, self.gnu_file(f'crt{self.core}.o'))
            libs = [self.gnu_file(x) for x in ('libgcc.a', 'libc.a', 'libm.a', f'lib{self.core}.a')]
        else:
            given = self.main.get('Switches', 'Ada', 'Linker', [])
            # The rest is for gcc as the linker's driver; runtime.xml is what tells it about ld/.
            args += [f'-L{self.runtime}/ld'] + [s for s in given if s.startswith(('-L', '-T'))]
            # Exceptions are not propagated in the light runtimes: leave libgcc's unwinder out.
            args += ['--defsym=__aeabi_unwind_cpp_pr0=0', '--defsym=__aeabi_unwind_cpp_pr1=0']
            libs = [self.gnu_file(x) for x in ('libgcc.a', 'libc.a')]
        self.must('ld.lld', args + objects + ['--start-lib', *runtime, '--end-lib', '--start-group', *libs, '--end-group',
                                              '-o', 'main.elf'])
        os.makedirs(os.path.dirname(exe), exist_ok=True)
        shutil.copyfile(f'{self.obj}/main.elf', exe)
        os.chmod(exe, 0o755)
        text, data, bss = map(int, self.gnu('size', exe).splitlines()[1].split()[:3])
        return text + data, data + bss

    def run(self):
        t = time.time()
        mains = self.main.get('Main', default=[])
        with cf.ThreadPoolExecutor(self.tools.count) as pool:
            if not mains:
                units = self.closure(pool, [f for f in self.owner if f.endswith('.adb') or f[:-1] + 'b' not in self.owner])
                print(f'{self.main.name}: {len(units)} units compiled for {self.core}, not linked ({time.time() - t:.1f} s)')
                return
            runtime = self.build_runtime(pool)
            units = self.closure(pool, mains)
        self.suffix = '.bc' if os.path.exists(f'{self.obj}/{units[0][:-4]}.bc') else '.o'
        main = mains[0][:-4]
        self.must('gnatbind', ['-nostdlib', '-I.', f'-I{os.path.dirname(runtime[0])}', *self.include, f'{main}.ali', '-o', 'b__main.adb'])
        code, out = self.compile('b__main.adb', ['-gnatA', '-gnatws', '-Os'])
        if code:
            die(out)
        exe = os.path.join(self.main.path(self.main.get('Exec_Dir', default='.')),
                           self.main.get('Executable', mains[0], 'Builder', main))
        flash, ram = self.link(units, runtime, exe)
        print(f'{os.path.relpath(exe)}: {len(units)} units, flash {flash} bytes, static RAM {ram} bytes ({time.time() - t:.1f} s)')


def main():
    p = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    s = p.add_subparsers(dest='command', required=True)
    s.add_parser('fetch')
    b = s.add_parser('build')
    b.add_argument('crate')
    b.add_argument('-X', action='append', default=[], metavar='NAME=VALUE')
    b.add_argument('-v', '--verbose', action='store_true')
    a = p.parse_args()
    if a.command == 'fetch':
        print(compiler())
    else:
        Build(a.crate, a.X, a.verbose).run()


if __name__ == '__main__':
    main()
