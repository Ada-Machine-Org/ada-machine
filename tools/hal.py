#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Builds, runs and proves the drivers of this repository.

    hal.py list [FAMILY...]             the demos and proofs
    hal.py build FAMILY [DEMO...]       builds demos, and prints their size
    hal.py run FAMILY [DEMO...]         also runs them and compares the output
    hal.py prove common [PROOF...]      GNATprove, for common/ or a family
    hal.py prove FAMILY [PROOF...]
    hal.py test                         the test of common/ on this computer
    hal.py registers [--check]          makes common/generated again
    hal.py fetch                        only downloads packages and runtimes

Without DEMO or PROOF it takes all of them. A family is a directory with the
file family.toml, which tools/README.md explains.

These options can also be variables of the environment:

    --pacs DIR       HAL_PACS      a directory with crates of registers, as
                                   rp_pac-2027.1.2/ or rp_pac-2027.1.2.tar.gz
    --runtimes DIR   HAL_RUNTIMES  a clone of ada-machine-runtimes
    --out DIR        HAL_OUT       for all files that it writes: build/
    --compiler NAME  RTS_COMPILER  llvm (default) or gcc
    -j N             HAL_JOBS      parallel jobs, 2

Without --pacs and --runtimes it downloads what tools/releases.toml names. The
compiler, gprbuild, gnatprove and the simulators are taken from PATH; for "gcc",
llvm-nm and llvm-objcopy too. "test" needs a gnatmake for this computer, and
HAL_NATIVE can name its directory. "registers" needs svdgen in PATH or SVDGEN.
"""
import argparse
import fcntl
import hashlib
import importlib.util
import os
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
import time
import tomllib
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, HERE)
from runtimes import Runtimes  # noqa: E402


def load(path):
    with open(path, 'rb') as f:
        return tomllib.load(f)


def write(path, text):
    """Keeps the time stamp of a file that does not change"""
    if os.path.exists(path) and open(path).read() == text:
        return
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, 'w') as f:
        f.write(text)


# --- Packages and runtimes -------------------------------------------------

def find_crate(args, crate):
    """The directory of a crate with registers"""
    places = [args.pacs] if args.pacs else [f'{args.out}/download']
    for place in places:
        if os.path.exists(f'{place}/{crate}.gpr'):
            return place
        found = sorted(d for d in (os.listdir(place) if os.path.isdir(place) else [])
                       if d.startswith(crate + '-'))
        folders = [d for d in found if os.path.isdir(f'{place}/{d}')]
        archives = [d for d in found if d.endswith('.tar.gz')]
        if folders:
            return f'{place}/{folders[-1]}'
        if archives:
            return unpack(f'{place}/{archives[-1]}', f'{args.out}/crates')
    if args.pacs:
        sys.exit(f'{args.pacs} has no {crate}')
    release = load(f'{HERE}/releases.toml')['pacs']
    name = f'{crate}-{release["version"]}.tar.gz'
    path = f'{args.out}/download/{name}'
    print(f'download {release["url"]}/{name}')
    with urllib.request.urlopen(f'{release["url"]}/{name}') as r:
        data = r.read()
    if hashlib.sha256(data).hexdigest() != release['sha256'][crate]:
        sys.exit(f'{name} is not the file that tools/releases.toml means')
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, 'wb') as f:
        f.write(data)
    return unpack(path, f'{args.out}/crates')


def unpack(archive, place):
    """-> the directory in the archive; it is unpacked only once"""
    with open(archive, 'rb') as f:
        mark = hashlib.sha256(f.read()).hexdigest()[:12]
    target = f'{place}/{mark}'
    if not os.path.isdir(target):
        os.makedirs(place, exist_ok=True)
        new = tempfile.mkdtemp(dir=place)
        with tarfile.open(archive) as t:
            t.extractall(new, filter='data')
        try:
            os.rename(new, target)
        except OSError:             # another hal.py was faster
            shutil.rmtree(new)
    return f'{target}/{os.listdir(target)[0]}'


def find_runtimes(args):
    if args.runtimes:
        return Runtimes(args.runtimes, args.compiler)
    release = load(f'{HERE}/releases.toml')['runtimes']
    target = f'{args.out}/download/runtimes-{release["commit"][:7]}'
    if not os.path.exists(f'{target}/tools/rts.py'):
        os.makedirs(target, exist_ok=True)
        for c in (['init', '-q'], ['fetch', '-q', '--depth=1', release['url'], release['commit']],
                  ['checkout', '-q', 'FETCH_HEAD']):
            subprocess.run(['git', '-C', target] + c, check=True)
    return Runtimes(target, args.compiler)


def prepare_pac(args, crate, device, work):
    """A project for the registers of one chip: what Alire makes of the crate"""
    source = find_crate(args, crate)
    for name in (f'{crate}.gpr', f'{crate}_sources.gpr'):
        write(f'{work}/{name}', open(f'{source}/{name}').read())
    link = f'{work}/src'
    if os.path.realpath(link) != os.path.realpath(f'{source}/src'):
        if os.path.lexists(link):
            os.remove(link)
        os.symlink(f'{source}/src', link)
    if f'when "{device}"' not in open(f'{work}/{crate}_sources.gpr').read():
        sys.exit(f'{crate} has no chip {device}')
    name = '_'.join(p.capitalize() for p in crate.split('_'))
    write(f'{work}/config/{crate}_config.gpr',
          f'abstract project {name}_Config is\n   Device := "{device}";\nend {name}_Config;\n')


# --- Projects --------------------------------------------------------------

PROJECT = '''--  Written by tools/hal.py
{withs}
project {name} is
   for Languages use ("Ada");
   for Target use Target_Options.Target_Name;
   for Runtime ("Ada") use Runtime_Build'Runtime ("Ada");
   for Source_Dirs use ({sources});
   for Object_Dir use "obj";
   for Exec_Dir use ".";
   for Create_Missing_Dirs use "True";
{main}   package Builder extends Target_Options.Builder is
{executable}   end Builder;
   package Compiler extends Target_Options.Compiler is
      for Default_Switches ("Ada") use ({switches});
   end Compiler;
   package Linker is
      for Default_Switches ("Ada") use Target_Options.Linker_Switches
        & ("-Wl,--gc-sections", "-Wl,-Map=" & Project'Project_Dir & "image.map");
   end Linker;
end {name};
'''


class Family:
    def __init__(self, name):
        self.name, self.folder = name, f'{ROOT}/{name}'
        if not os.path.exists(f'{self.folder}/family.toml'):
            sys.exit(f'{name}/family.toml is missing')
        self.spec = load(f'{self.folder}/family.toml')
        self.demos = self.spec.get('demos', {})
        self.proofs = self.spec.get('proofs', {})

    def sources(self, spec, *more):
        device = spec.get('device', self.spec.get('device'))
        found = [f'{ROOT}/common/src', f'{ROOT}/common/generated', f'{self.folder}/src',
                 f'{self.folder}/src/{device}', *(f'{self.folder}/{m}' for m in more)]
        return [d for d in found if os.path.isdir(d)]


def families():
    return sorted(d for d in os.listdir(ROOT) if os.path.exists(f'{ROOT}/{d}/family.toml'))


def quoted(words):
    return ', '.join(f'"{w}"' for w in words)


def make_project(args, runtimes, family, spec, work, name, sources, main=None, switches=()):
    """Runtime, registers and a project file -> (environment, settings)"""
    chip = {k: spec.get(k, family.spec.get(k)) for k in ('runtime', 'profile', 'pac', 'device')}
    settings = {**family.spec.get('settings', {}), **spec.get('settings', {})}
    #  Demos with the same settings share the compiled runtime
    tag = '-'.join([chip['runtime'], chip['profile'] or 'light', args.compiler]
                   + [f'{k}_{v}' for k, v in sorted(settings.items())])
    runtime = f'{args.out}/runtimes/{family.name}/{tag}'
    env, values = runtimes.prepare(chip['runtime'], chip['profile'] or 'light', settings, runtime)
    paths = [runtime]
    withs = [f'with "{p}.gpr";' for p in runtimes.projects(runtime)]
    if chip['pac']:
        pac = f'{work}/pac'
        prepare_pac(args, chip['pac'], chip['device'], pac)
        withs.append(f'with "{chip["pac"]}.gpr";')
        paths.append(pac)
    env['GPR_PROJECT_PATH'] = ':'.join([env['GPR_PROJECT_PATH']] + paths)
    write(f'{work}/{name}.gpr', PROJECT.format(
        withs='\n'.join(withs), name=name.capitalize(), sources=quoted(sources),
        main=f'   for Main use ("{main}.adb");\n' if main else '',
        executable=f'      for Executable ("{main}.adb") use "{main}.elf";\n' if main else '',
        switches=quoted(switches)))
    return env, values


def gprbuild(args, project, env):
    """-> whether it is good; prints messages"""
    #  -s: also if only the switches are different from the last time
    command = ['gprbuild', '-q', '-p', '-s', f'-j{args.jobs}', '-P', project]
    if args.compiler == 'llvm':
        command.insert(2, '--target=llvm')
    r = subprocess.run(command, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    for line in r.stdout.splitlines():
        #  GPRbuild knows no assembler for LLVM, and clang needs no libgcc
        if not re.search(r"^kb: info: .*'Asm_Cpp'|unused during compilation: '-static-libgcc'", line):
            print(line)
    return r.returncode == 0


# --- Demos -------------------------------------------------------------------

class Job:
    """One demo, for the simulator of its family"""

    def __init__(self, family, name, spec, work, runtimes, settings):
        self.family, self.name, self.spec = family, name, spec
        self.work, self.runtimes, self.settings = work, runtimes, settings
        self.elf = f'{work}/{spec["main"]}.elf'
        self.seconds = spec.get('seconds', 2)           # of the simulated chip
        self.expect = {}
        for source, lines in spec.get('expect', {}).items():
            lines = [lines] if isinstance(lines, str) else lines
            #  "@FILE" stands for the lines "expect" of this file
            self.expect[source] = [
                x for line in lines
                for x in (load(f'{ROOT}/{line[1:]}')['expect'] if line.startswith('@') else [line])]

    def program(self, name):
        """The path of a program, or a message that it is missing"""
        path = shutil.which(name)
        if not path:
            raise Skip(f'{name} is not in PATH')
        return path

    def missing(self, result):
        return [f'{source}: {line}' for source, lines in self.expect.items() for line in lines
                if not re.search(line, result.get(source, ''), re.M)]

    def finished(self, result):
        """Whether the simulator can stop: all that was expected is there"""
        return bool(self.expect) and not self.missing(result)

    def start(self, command, name='uart', limit=None):
        """Runs a program that does not end, until the text that it writes is
        what the demo expects -> its text. limit: seconds of this computer"""
        path = f'{self.work}/simulator.log'
        with open(path, 'w') as log:
            process = subprocess.Popen(command, stdout=log, stderr=subprocess.STDOUT,
                                       stdin=subprocess.DEVNULL, cwd=self.work)
        end, text = time.monotonic() + (limit or 20 * self.seconds), ''
        try:
            while time.monotonic() < end and process.poll() is None:
                time.sleep(0.1)
                if os.path.getsize(path) > 10_000_000:
                    break
                text = open(path, errors='replace').read()
                if self.finished({name: re.sub(r'\x1b\[[0-9;]*m', '', text).replace('..\n', '\n')}):
                    break
        finally:
            process.kill()
            process.wait()
        return open(path, errors='replace').read()


class Skip(Exception):
    pass


def size(elf):
    """Bytes of code, constants and variables; not the stacks -> text"""
    r = subprocess.run(['llvm-size', '-A', elf], capture_output=True, text=True)
    sums = {'code': 0, 'data': 0, 'bss': 0}
    for name, number in re.findall(r'^(\.\S+) +(\d+) ', r.stdout, re.M):
        for kind, start in (('code', r'\.(text|rodata|ARM\.exidx)'), ('data', r'\.data'), ('bss', r'\.bss')):
            if re.match(start, name):
                sums[kind] += int(number)
    return ', '.join(f'{k} {v}' for k, v in sums.items())


def simulator(family):
    spec = importlib.util.spec_from_file_location(f'{family.name}_simulator', f'{family.folder}/simulator.py')
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def demo(args, runtimes, family, name, run):
    """-> "PASS", "FAIL", "SKIP" or "BUILT" """
    spec = family.demos[name]
    label = f'{family.name} {name} ({args.compiler})'
    if args.compiler not in spec.get('compilers', ['llvm', 'gcc']):
        print(f'SKIP {label}: not for this compiler')
        return 'SKIP'
    work = f'{args.out}/demos/{family.name}-{args.compiler}/{name}'
    switches = [spec.get('optimize', family.spec.get('optimize', '-O2')), '-g', '-gnat2022', '-gnatwa', '-gnatw.X',
                *spec.get('switches', family.spec.get('switches', []))]
    env, settings = make_project(args, runtimes, family, spec, work, 'demo',
                                 family.sources(spec, 'demos'), spec['main'], switches)
    job = Job(family, name, spec, work, runtimes, settings)
    if os.path.exists(job.elf):
        os.remove(job.elf)
    if not gprbuild(args, f'{work}/demo.gpr', env):
        print(f'FAIL {label}: does not build')
        return 'FAIL'
    print(f'     {label}: {size(job.elf)}')
    if not run:
        return 'BUILT'
    try:
        result = simulator(family).run(job)
    except Skip as e:
        print(f'SKIP {label}: {e}')
        return 'SKIP'
    for source, text in result.items():
        write(f'{work}/{source}.txt', text)
        for line in text.splitlines():
            print(f'  {source}> {line}')
    bad = [f'missing in {x}' for x in job.missing(result)]
    bad += [f'unwanted in {source}: {line}' for source, lines in spec.get('refuse', {}).items()
            for line in lines if re.search(line, result.get(source, ''), re.M)]
    if result.get('errors', '').strip():
        bad.append('the simulator has complaints')
    for x in bad:
        print(f'  {x}')
    print(f'{"FAIL" if bad else "PASS"} {label}')
    return 'FAIL' if bad else 'PASS'


# --- Proofs ------------------------------------------------------------------

def prove(args, runtimes, family, name):
    """Runs GNATprove on some units, as an application does: it sees only the
    specifications of the runtime -> whether all is proved"""
    spec = family.proofs[name]
    label = f'{family.name} {name}'
    work = f'{args.out}/proofs/{family.name}/{name}'
    #  Two GNATprove for one project would write the same files
    os.makedirs(work, exist_ok=True)
    lock = open(f'{work}/lock', 'w')
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        sys.exit(f'{label}: another hal.py proves it')
    sources = [f'{ROOT}/{d}' for d in spec['sources']] if 'sources' in spec else family.sources(spec, 'demos', 'proof')
    env, _ = make_project(args, runtimes, family, spec, work, 'proof', sources, switches=['-gnat2022'])
    #  GNATprove needs no object of the runtime, only its sources
    command = ['gnatprove', '-P', f'{work}/proof.gpr', f'--level={args.level or spec.get("level", 1)}',
               f'-j{args.jobs}', '--output=oneline', '--checks-as-errors=off', '--report=fail',
               '-u', *spec['units']]
    report = f'{work}/obj/gnatprove/gnatprove.out'
    if os.path.exists(report):
        os.remove(report)
    r = subprocess.run(command, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    write(f'{work}/gnatprove.txt', r.stdout)
    #  For each register of a PAC a warning says that its address is not exact
    shown = [x for x in r.stdout.splitlines()
             if x.strip() and not re.search(r'^Phase|^Summary|^Success|: info: |^\w*pac\w*[-.].*imprecise', x)]
    messages = [x for x in shown if re.search(r': (error|high|medium|low|warning):?', x)]
    unproved = [x for x in messages if not re.search(r': warning:', x)]
    known = {k: [x for x in unproved if re.search(k, x)] for k in spec.get('known', [])}
    unproved = [x for x in unproved if not any(x in found for found in known.values())]
    for x in shown:
        print('   ', x)
    text = open(report).read() if os.path.exists(report) else ''
    total = re.search(r'^Total +(\d+)', text, re.M)
    bad = bool(r.returncode or unproved or not total or not int(total[1]))
    bad |= left_out(spec, text, sources) | unprotected(spec, sources)
    for k, found in known.items():
        print(f'    known: {len(found)} messages with "{k}"')
    print(f'{"FAIL" if bad else "PASS"} {label}: {total[1] if total else 0} checks, {len(unproved)} messages'
          + (f', {sum(len(f) for f in known.values())} known' if known else ''))
    return not bad


def unprotected(spec, sources):
    """GNATprove sees a data race for each register that a handler uses, so a
    proof has to accept these messages, and then it does not find a real race.
    This looks for one thing that would be real: a register of one of these
    packages that the file uses outside of its protected body"""
    bad = False
    for file, names in spec.get('only_protected', {}).items():
        path = [f'{d}/{file}' for d in sources if os.path.exists(f'{d}/{file}')]
        if not path:
            print(f'    {file}: no such file')
            bad = True
            continue
        text = re.sub(r'--.*', '', open(path[0]).read())
        text, n = re.subn(r'\bprotected body (\w+)\b.*?\bend \1;', lambda m: '\n' * m[0].count('\n'), text, flags=re.S)
        if not n:
            print(f'    {file}: no protected body')
            bad = True
        #  Registers have names in upper case. The others are subprograms of a
        #  driver or of a small package for one register
        use = rf'\b(?:{"|".join(names)})\.(?:[A-Z][A-Z0-9_]+\b|(?:Configure|Flush|Read|Write|Get|Put)\w*)'
        for line, part in enumerate(text.splitlines(), 1):
            for found in re.findall(use, part):
                print(f'    {file}:{line}: {found} outside of the protected object')
                bad = True
    return bad


def left_out(spec, report, sources):
    """Names the units that GNATprove did not analyze at all, and the bodies
    that it left out: it says so only in its report"""
    bad = False
    analyzed = dict(re.findall(r'^in unit (\S+), (\d+) subprograms and packages out of', report, re.M))
    for unit in spec['units']:
        if not int(analyzed.get(unit[:-4], 0)):
            print(f'    {unit}: nothing was analyzed')
            bad = True
    known = spec.get('not_in_spark', [])
    for where, file, line in re.findall(r'^  (\S+ at ([\w.-]+):(\d+).*?) skipped', report, re.M):
        path = [f'{d}/{file}' for d in sources if os.path.exists(f'{d}/{file}')]
        text = ' '.join(open(path[0]).read().splitlines()[int(line) - 1:]).split(';')[0] if path else ''
        #  An instance of a generic unit of the runtime, as an unchecked conversion
        if re.search(r'\bis\s+new\s+(Ada|System|GNAT|Interfaces)\.', text) or any(k in where for k in known):
            continue
        print(f'    not analyzed: {where}')
        bad = True
    return bad


def native_test(args):
    work = f'{args.out}/test'
    os.makedirs(work, exist_ok=True)
    env = dict(os.environ)
    if 'HAL_NATIVE' in env:
        env['PATH'] = env['HAL_NATIVE'] + ':' + env['PATH']
    sources = [f'-I{ROOT}/common/{d}' for d in ('src', 'generated', 'tests')]
    subprocess.run(['gnatmake', '-q', f'-j{args.jobs}', '-gnat2022', '-gnatwa', '-gnata', '-g', *sources,
                    'common_test.adb'], cwd=work, env=env, check=True)
    r = subprocess.run([f'{work}/common_test', f'{ROOT}/common/bme280_registers.txt'],
                       stdout=subprocess.PIPE, text=True)
    print(r.stdout.rstrip())
    expected = load(f'{ROOT}/common/bme280_expected.toml')['expect']
    good = not r.returncode and 'DONE' in r.stdout and 'FAILED' not in r.stdout
    #  Once for I2C, once for SPI
    good &= all(len(re.findall(x, r.stdout, re.M)) == 2 for x in expected)
    print(f'{"PASS" if good else "FAIL"} common')
    return good


def registers(args):
    svdgen = shutil.which(os.environ.get('SVDGEN', 'svdgen'))
    if not svdgen:
        sys.exit('svdgen is not in PATH: it is a file of each release of ada-machine-svd')
    command = [svdgen, 'remote'] + (['--check'] if args.check else [])
    command += [f'{ROOT}/common/bme280.svd', 'BME280_Registers', f'{ROOT}/common/generated']
    return subprocess.run(command).returncode == 0


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument('command', choices=['list', 'build', 'run', 'prove', 'test', 'registers', 'fetch'])
    p.add_argument('names', nargs='*')
    p.add_argument('--pacs', default=os.environ.get('HAL_PACS'))
    p.add_argument('--runtimes', default=os.environ.get('HAL_RUNTIMES'))
    p.add_argument('--out', default=os.environ.get('HAL_OUT', f'{ROOT}/build'))
    p.add_argument('--compiler', choices=['llvm', 'gcc'], default=os.environ.get('RTS_COMPILER', 'llvm'))
    p.add_argument('--level', help='for prove, instead of the one in family.toml')
    p.add_argument('--check', action='store_true', help='for registers: only compare')
    p.add_argument('-j', '--jobs', default=os.environ.get('HAL_JOBS', '2'))
    sys.stdout.reconfigure(line_buffering=True)
    args = p.parse_intermixed_args()
    args.out = os.path.abspath(args.out)
    if args.command == 'test':
        sys.exit(not native_test(args))
    if args.command == 'registers':
        sys.exit(not registers(args))
    if args.command == 'list':
        for name in args.names or families():
            family = Family(name)
            print('\n'.join([f'{name} {x}' for x in family.demos]
                            + [f'{name} {x} (proof)' for x in family.proofs]))
        return
    runtimes = find_runtimes(args)
    if args.command == 'fetch':
        for crate in load(f'{HERE}/releases.toml')['pacs']['sha256']:
            print(find_crate(args, crate))
        print(runtimes.root)
        return
    if not args.names:
        p.error('which family?')
    family, names = Family(args.names[0]), args.names[1:]
    known = family.proofs if args.command == 'prove' else family.demos
    for name in names:
        if name not in known:
            p.error(f'{family.name} has no {name}: {", ".join(known)}')
    if args.command == 'prove':
        good = [prove(args, runtimes, family, n) for n in names or known]
        sys.exit(not all(good))
    results = [demo(args, runtimes, family, n, args.command == 'run') for n in names or known]
    sys.exit('FAIL' in results)


if __name__ == '__main__':
    main()
