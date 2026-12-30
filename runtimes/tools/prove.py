#!/usr/bin/env python3
"""Runs GNATprove on the units of proof/projects.toml.

    prove.py [NAME...]            checks; fails if a check is unproved that
                                  proof/unproved.txt does not list, or if a
                                  listed one is proved now
    prove.py --update [NAME...]   writes the list

A line of the list names a check that nobody has proved yet: project, file,
subprogram or line text, kind of check. It is a debt, not a justification; the
sources contain neither assumptions nor justified messages.

The analysis runs with the host's Ada runtime, as the units depend on nothing
of the target but System and the settings.
"""
import argparse
import os
import re
import shutil
import subprocess
import sys
import tomllib

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import gen_leaves  # noqa: E402
import rts  # noqa: E402

ROOT = os.path.dirname(HERE)
LIST = f'{ROOT}/proof/unproved.txt'

PROJECT = '''project Proof is
   for Source_Dirs use ("src");
   for Object_Dir use "obj";
   package Compiler is
      for Default_Switches ("Ada") use ("-gnatg", "-gnat2022", "-gnatws");
   end Compiler;
end Proof;
'''


def spec_file(unit):
    """The name of the file with the specification of a unit"""
    if unit.split('.')[0] in ('ada', 'gnat', 'interfaces', 'system'):
        return subprocess.run(['llvm-gnatkr', unit + '.ads'], capture_output=True,
                              text=True, check=True).stdout.strip()
    return unit.replace('.', '-') + '.ads'


def closure(leaf, units):
    """The files of the runtime that the units need, except those the host's
    runtime has in the same form."""
    host = {'system.ads', 'interfac.ads', 's-stoele.ads', 's-stoele.adb',
            's-maccod.ads', 'ada.ads'}
    todo, done = list(units), set()
    while todo:
        f = todo.pop()
        if f in done or f in host or f not in leaf.found:
            continue
        done.add(f)
        crate, sub, _ = leaf.found[f]
        path = f'{ROOT}/leaves/{crate}/{sub}/{f}' if crate == leaf.crate else f'{ROOT}/{crate}/{sub}/{f}'
        text = open(path).read()
        other = f[:-4] + ('.adb' if f.endswith('.ads') else '.ads')
        todo.append(other)
        for m in re.finditer(r'^\s*(?:private\s+|limited\s+)*with\s+([^;]+);', text, re.M):
            for name in m[1].split(','):
                name = name.strip().lower()
                while re.fullmatch(r'[\w.]+', name):
                    todo.append(spec_file(name))
                    if '.' not in name:
                        break
                    name = name.rsplit('.', 1)[0]
    return done


def prove(name, spec, jobs):
    """-> set of unproved checks, number of checks"""
    match = re.fullmatch('(light_tasking|light|embedded)_(.*)', spec['leaf'])
    leaf = gen_leaves.Leaf(gen_leaves.load(f'families/{match[2]}.toml'), match[1])
    files = closure(leaf, spec['units'])
    unproved, total = set(), 0
    for n, variant in enumerate(spec.get('variants', [{}])):
        work = f'{rts.OUT}/proof/{name}-{n}'
        if os.path.isdir(f'{work}/src'):
            shutil.rmtree(f'{work}/src')
        os.makedirs(f'{work}/src')
        with open(f'{ROOT}/leaves/{spec["leaf"]}/alire.toml', 'rb') as f:
            manifest = tomllib.load(f)
        values = rts.config(manifest, {k: str(v) for k, v in variant.items()})
        rts.write_config(spec['leaf'], manifest['version'], values, f'{work}/config')
        shutil.copy(f'{work}/config/{spec["leaf"]}_config.ads', f'{work}/src')
        for f in files:
            crate, sub, _ = leaf.found[f]
            base = f'{ROOT}/leaves/{crate}' if crate == leaf.crate else f'{ROOT}/{crate}'
            shutil.copy(f'{base}/{sub}/{f}', f'{work}/src')
        rts.write(f'{work}/proof.gpr', PROJECT)
        cmd = ['gnatprove', '-P', f'{work}/proof.gpr', f'--level={spec.get("level", 1)}',
               f'-j{jobs}', '--report=fail', '--output=oneline', '--checks-as-errors=off',
               '-u'] + spec['units']
        r = subprocess.run(cmd, capture_output=True, text=True)
        text = r.stdout + r.stderr
        m = re.search(r'^Total\s+(\d+)', open(f'{work}/obj/gnatprove/gnatprove.out').read()
                      if os.path.exists(f'{work}/obj/gnatprove/gnatprove.out') else '', re.M)
        if r.returncode or not m or int(m[1]) == 0:
            print(text)
            sys.exit(f'{name}: GNATprove failed')
        total += int(m[1])
        for line in text.splitlines():
            m = re.match(r'^([\w-]+\.ad[sb]):(\d+):\d+: (?:high|medium|low): (.*)$', line)
            if m:
                source = open(f'{work}/src/{m[1]}').read().splitlines()[int(m[2]) - 1].strip()
                what = re.sub(r', cannot prove .*| \[.*', '', m[3])
                what = re.sub(r' \(e\.g\..*', '', what)
                unproved.add(f'{name} | {m[1]} | {source} | {what}')
                print('   ', line)
    return unproved, total


def main():
    p = argparse.ArgumentParser(description=__doc__,
                                formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument('--update', action='store_true')
    p.add_argument('-j', '--jobs', default='2')
    p.add_argument('names', nargs='*')
    args = p.parse_args()
    projects = gen_leaves.load('proof/projects.toml')
    listed = set(open(LIST).read().splitlines()) if os.path.exists(LIST) else set()
    result, bad = set(), 0
    names = args.names or list(projects)
    for name in names:
        unproved, total = prove(name, projects[name], args.jobs)
        result |= unproved
        print(f'{name}: {total} checks in {len(projects[name].get("variants", [{}]))} variants, '
              f'{len(unproved)} different ones unproved')
    old = {x for x in listed if x.split(' | ')[0] in names}
    if args.update:
        rest = listed - old
        with open(LIST, 'w') as f:
            f.write(''.join(x + '\n' for x in sorted(rest | result)))
        return
    for x in sorted(result - old):
        bad += 1
        print(f'new unproved check: {x}')
    for x in sorted(old - result):
        bad += 1
        print(f'proved now, remove it from proof/unproved.txt: {x}')
    sys.exit(1 if bad else 0)


if __name__ == '__main__':
    main()
