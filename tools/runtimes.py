# SPDX-License-Identifier: Apache-2.0
"""The only file that knows how the repository of the runtimes is built up.

It uses two programs of that repository as modules: tools/rts.py, which makes a
copy of a runtime with its settings, and tools/simulate.py, which talks to
Renode and reads the text that Ada.Text_IO writes to memory. It works with one
crate for each profile (light_tasking_rp2040) and with one crate for each family
and the variable RTS_PROFILE (rp2040_rts): rts.py takes the same name for both.
"""
import os
import sys


class Runtimes:
    def __init__(self, root, compiler):
        self.root = os.path.abspath(root)
        if not os.path.exists(f'{self.root}/tools/rts.py'):
            sys.exit(f'{root} has no runtimes')
        #  rts.py reads it when it is loaded
        os.environ['RTS_COMPILER'] = compiler
        sys.path.insert(0, f'{self.root}/tools')
        import rts
        import simulate
        self.rts, self.simulate = rts, simulate

    def prepare(self, family, profile, settings, work):
        """Makes the runtime in the directory work -> (environment for gprbuild,
        value of each setting)"""
        text = {k: str(v) for k, v in settings.items()}
        env, variables = self.rts.prepare(f'{profile}_{family}', text, work)
        return env, {name: v[1] for name, v in variables.items()}

    def projects(self, work):
        """The project files that an application needs"""
        names = ('runtime_build', 'ravenscar_build', 'target_options')
        return [n for n in names if os.path.exists(f'{work}/{n}.gpr')]

    def console(self, elf):
        """The address of the buffer of Ada.Text_IO, or None"""
        return self.simulate.symbol(elf, '_SEGGER_RTT')
