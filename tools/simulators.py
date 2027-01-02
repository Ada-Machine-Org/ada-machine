# SPDX-License-Identifier: Apache-2.0
"""Simulators that more than one family can use. <family>/simulator.py calls
one of these functions, or starts a program of its own.

Each returns a dictionary name: text. "console" is what the program wrote with
Ada.Text_IO, other names are UARTs, and "errors" what the simulator complains
about: a demo fails if there is any text.
"""
import json
import os
import re
import subprocess


def renode(job, platform, commands=(), models=(), uarts=(), remove=('ApplySVD',), final=()):
    """Runs the image of the job in Renode, in steps of simulated time.

    platform   description of the machine: a path, or "renode:" and a path in
               the installation of Renode, as renode:platforms/cpus/stm32f4.repl
    commands   for the monitor, after the image is loaded: a string, or a
               function that gets the time in seconds and is called in each step
    models     files in C# with peripherals, and .repl files that use them
    uarts      name for the result: name in Renode, {"uart": "sysbus.usart2"}
    remove     lines of the platform with one of these words are left out. The
               platforms of Renode download an SVD, only for names in the log
    final      name for the result: command for the monitor at the end
    """
    simulate = job.runtimes.simulate
    installed = os.path.dirname(os.path.realpath(job.program('renode')))
    if platform.startswith('renode:'):
        platform = f'{installed}/{platform[7:]}'
    lines = [x for x in open(platform) if not any(w in x for w in remove)]
    path = f'{job.work}/platform.repl'
    with open(path, 'w') as f:
        f.writelines(lines)
    result, errors = {'console': ''}, ''
    log_file = f'{job.work}/renode.log'
    process, log, port = simulate.start_renode(log_file)
    try:
        monitor = simulate.Renode(port)
        for m in models:
            if m.endswith('.cs'):
                monitor.command(f'include @{os.path.abspath(m)}')
        monitor.command('mach create "chip"')
        monitor.command(f'machine LoadPlatformDescription @{path}')
        for m in models:
            if m.endswith('.repl'):
                monitor.command(f'machine LoadPlatformDescription @{os.path.abspath(m)}')
        for name, uart in dict(uarts).items():
            if os.path.exists(f'{job.work}/{name}.txt'):
                os.remove(f'{job.work}/{name}.txt')
            monitor.command(f'{uart} CreateFileBackend @{job.work}/{name}.txt true')
        monitor.command(f'sysbus LoadELF @{job.elf}')
        for c in commands:
            if isinstance(c, str):
                monitor.command(c)
        address = job.runtimes.console(job.elf)
        console = simulate.Console(monitor.memory, address, store=monitor.store) if address else None
        monitor.command('emulation SetAdvanceImmediately true')
        time, step = 0.0, max(0.01, job.seconds / 200)
        while time < job.seconds and not job.finished(result):
            for c in commands:
                if callable(c) and (text := c(time)):
                    monitor.command(text)
            monitor.step(step)
            time += step
            if console:
                console.poll()
                result['console'] = console.text.decode('latin-1')
            for name in dict(uarts):
                result[name] = read(f'{job.work}/{name}.txt')
        for name, command in dict(final).items():
            answer = monitor.command(command)
            result[name] = re.sub(r'\x1b\[[0-9;]*m', '', answer)
    except (EOFError, OSError, RuntimeError, ValueError) as e:
        errors += f'the simulator stopped: {e}\n'
    finally:
        process.terminate()
        try:
            process.wait(10)
        except subprocess.TimeoutExpired:
            process.kill()
            process.wait()
        log.join()
    errors += ''.join(x for x in open(log_file, errors='replace') if 'MODEL ERROR' in x)
    result['errors'] = errors
    return result


def simavr(job, mcu, hertz):
    """Runs the image in simavr. Its log has what the UARTs send; the name of
    the result is "uart" for all of them. There is no device at the TWI and the
    SPI; for these write a program with libsimavr, and start it with program()."""
    hexfile = f'{job.work}/image.hex'
    subprocess.run(['llvm-objcopy', '-O', 'ihex', job.elf, hexfile], check=True)
    text = job.start(['simavr', '-m', mcu, '-f', str(hertz), 'image.hex'])
    text = re.sub(r'\x1b\[[0-9;]*m', '', text)
    #  A line of the program ends with "..", for CR and LF
    lines = [re.sub(r'\.\.?$', '', x) for x in text.splitlines() if not x.startswith('Loaded ')]
    return {'uart': '\n'.join(lines) + '\n', 'errors': ''}


def program(job, command):
    """Runs a program that writes the result to its output, as JSON"""
    r = subprocess.run(command, capture_output=True, text=True, cwd=job.work, timeout=600)
    with open(f'{job.work}/simulator.log', 'w') as f:
        f.write(r.stdout + r.stderr)
    if r.returncode:
        return {'errors': r.stderr or f'the simulator ended with {r.returncode}'}
    return json.loads(r.stdout)


def read(path):
    try:
        with open(path, errors='replace', newline='') as f:
            return f.read().replace('\r', '')
    except FileNotFoundError:
        return ''
