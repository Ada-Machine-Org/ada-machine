<!-- SPDX-License-Identifier: Apache-2.0 -->

# Tools

`hal.py` does everything. It needs only Python 3.11 or later.

```bash
tools/hal.py list
```

| Command | What it does |
|---|---|
| `hal.py list` | shows all demos and proofs |
| `hal.py build FAMILY [DEMO...]` | builds demos and prints their size |
| `hal.py run FAMILY [DEMO...]` | also runs them in a simulator and compares the output |
| `hal.py prove FAMILY [PROOF...]` | runs GNATprove. `FAMILY` can also be `common` |
| `hal.py test` | tests `common/` on your computer, without a simulator |
| `hal.py registers [--check]` | makes `common/generated` again from `common/bme280.svd` |
| `hal.py fetch` | only downloads the register packages and the runtimes |

## What you need in PATH

| For | Programs |
|---|---|
| `build` | `gprbuild` and the compiler: GNAT-LLVM, or with `--compiler=gcc` GNAT with GCC for the chip. `llvm-nm`, `llvm-size` and `llvm-objcopy` are needed for both |
| `run avr` | `simavr`, `gcc`, libelf, and the library of simavr 1.6, installed or as sources after `make`: then `HAL_SIMAVR` names the directory `simavr` in them |
| `run rp2040` | `node`, and rp2040js 1.4.4: `RTS_RP2JS` names the directory `node_modules` with it |
| `run stm32f4`, `run samd51` | `renode`, tested with 1.17.1 |
| `prove` | `gnatprove`, and GNAT-LLVM |
| `test` | `gnatmake` for your computer. `HAL_NATIVE` can name its directory |

## Where packages and runtimes come from

Without an option, `hal.py` downloads the versions in `releases.toml`. To test others, name them:

```bash
tools/hal.py run avr --pacs=../pacs --runtimes=../ada-machine-runtimes
```

The AVR needs `--pacs` until there is a release after 2027.01.002: its drivers use `UBRR` as a record, which the SVD
repository has since the commit 1abeba0. `releases.toml` can name only packages that are released.

`--pacs` is a directory with crates, unpacked or as `.tar.gz`. `--runtimes` is a clone of the repository of the
runtimes. `--out` is the place for all files that the tool writes, `build/` by default. Two calls for the same
family at the same time need different `--out`. The variables `HAL_PACS`, `HAL_RUNTIMES`, `HAL_OUT`, `HAL_JOBS` and
`RTS_COMPILER` do the same as the options.

| File | Content |
|---|---|
| `hal.py` | commands, project files, GNATprove |
| `runtimes.py` | the only file that knows how the repository of the runtimes is built up |
| `simulators.py` | what several families need to run a simulator |
| `releases.toml` | the versions that are downloaded |

## The directory of a family

| File | Content |
|---|---|
| `family.toml` | the demos and proofs |
| `simulator.py` | starts the simulator |
| `src/` | the drivers |
| `src/DEVICE/` | units that differ from chip to chip, if there are any |
| `demos/` | the main programs |
| `proof/` | units only for GNATprove, if there are any |
| `FINDINGS.md` | what was good, awkward or wrong in the register packages |

### family.toml

```toml
runtime = "stm32f4"                     # family of the runtimes
pac = "stm32_pac"                       # crate with the registers
device = "stm32f407"                    # its chip
settings = { Device = "stm32f407" }     # variables of the runtime
optimize = "-O2"                        # -O2 is the default

[demos.serial]
main = "demo_serial"                    # demos/demo_serial.adb
profile = "light"                       # or light_tasking
seconds = 0.5                           # limit, in simulated time
expect.uart2 = ['^hello$']              # regular expressions: each must be there
expect.console = ['^DONE$']
refuse.console = ['^FAILED']            # must not be there

[proofs.drivers]
units = ["drivers.ads"]                 # instances of the generic drivers
profile = "light_tasking"
level = 1                               # of GNATprove
```

- `pac`, `device`, `runtime`, `settings`, `optimize` and `switches` (for the compiler) can also be in a demo.
  Without `profile`, it is `light`.
- The names after `expect` and `refuse` are those in the result of `simulator.py`. `console` is what the program
  writes with `Ada.Text_IO`.
- `'@common/bme280_expected.toml'` in `expect` stands for the lines of that file.
- A demo passes if all expected lines are there, none of the refused ones, and the simulator has no complaints.
- A demo with `compilers = ["llvm"]` is only for this compiler.
- In a proof, `sources` replaces the directories. `not_in_spark` lists parts of names that GNATprove may leave
  out. Otherwise a proof fails if GNATprove has not analyzed a unit, or a part of it.
- In a proof, `known` lists regular expressions for messages of GNATprove that we can't avoid. They are printed, but
  the proof doesn't fail. Each needs a reason in a comment and in `FINDINGS.md`. A message that is accepted also
  hides a real mistake of the same kind, so such a proof says nothing about it.
- `only_protected` is for drivers with an interrupt, where messages about data races are in `known`: a table of a file
  and the names of packages with registers, as `{ "my_driver.adb" = ["U"] }`. The proof fails if the file uses a
  register of them outside of its protected body. This only reads the text of this one file.
- All files of `demos/` are in the same project. A demo only compiles what it needs, so a unit with a protected
  object does not disturb a demo with the profile `light`.

### simulator.py

It has one function:

```python
def run(job):
    return simulators.renode(job, 'renode:platforms/cpus/stm32f4.repl', uarts={'uart2': 'sysbus.usart2'})
```

`job` has `elf`, `name`, `spec` (the table of the demo), `settings` (all variables of the runtime), `seconds`,
`work` (a directory for files), `runtimes`, `expect`, `program(NAME)` (the path of a program, or the demo is skipped)
and `finished(result)`. The result is a dictionary with a text for each name. `errors` is what the simulator
complains about: a demo fails if there is any. Each text is also in a file in the directory of the demo.
