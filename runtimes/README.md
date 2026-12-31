# Runtimes

The Ada runtimes of Ada Machine, for [gnat-llvm](https://github.com/Ada-Machine-Org/gnat-llvm). That compiler comes without a runtime for any target, so everything a program needs is here: the Ada library, the tasking kernel, the compiler's support routines, start-up code and linker scripts. [docs/STATUS.md](docs/STATUS.md) says for each runtime what has been tested, and where; [docs/PROFILES.md](docs/PROFILES.md) what each profile has to do; [docs/PROVING.md](docs/PROVING.md) what GNATprove can prove about a program that uses them. Boards, settings and flashing: [docs/chips/](docs/chips/).

## Using one

A project depends on one runtime crate, named `<profile>_<chip>`:

| Profile | Tasking | Exceptions | Controlled types |
|---|---|---|---|
| `light` | no | handled only in the subprogram that raises them | no |
| `light_tasking` | Jorvik | as in `light` | no |
| `embedded` | Jorvik | propagated | yes |

[docs/embedded.md](docs/embedded.md) describes the third profile, and [docs/chips/](docs/chips/) the settings for common boards, how to write a program to them and how to read its output.

```toml
[[depends-on]]
light_tasking_stm32f4 = "*"

[configuration.values]
light_tasking_stm32f4.Device = "stm32f411"
light_tasking_stm32f4.HSE_Hz = 25_000_000
```

```ada
with "runtime_build.gpr";
with "ravenscar_build.gpr";    --  not for a light runtime
with "target_options.gpr";

project Blinky is
   for Target use Runtime_Build'Target;
   for Runtime ("Ada") use Runtime_Build'Runtime ("Ada");
   for Main use ("blinky.adb");
   ...
   package Builder  renames Target_Options.Builder;
   package Compiler renames Target_Options.Compiler;
   package Linker   renames Target_Options.Linker;
end Blinky;
```

The `alire.toml` of each crate lists its variables with their meaning: the chip, the clock, the sizes of the stacks and of the console. The runtime is compiled with them, and the compiler or the linker refuses values the chip cannot have.

## No default UART

`Ada.Text_IO` writes into a buffer in memory and touches no peripheral. That is the main difference from other GNAT runtimes. The buffer has the layout of SEGGER RTT, so a debug probe shows the text while the program runs (OpenOCD: `rtt setup`, probe-rs, J-Link RTT Viewer). An application that wants the text on a UART or on USB takes it from the package `Console_FIFO` and sends it where it likes. Writing never waits; what does not fit is counted in `Console_FIFO.Dropped`. `Console_Size = 0` removes all of it.

An unhandled exception and a processor fault write a line there too, and then stop the program, or restart it with `Restart_On_Fault = true`. An application can have its own handler for each: [for exceptions](docs/PROFILES.md#a-handler-of-the-application) and [for faults](docs/PROFILES.md#a-handler-for-faults-of-the-processor).

## How it is built

```
leaves/<profile>_<family>   the crates to depend on; generated, committed
rts_support_<family>        clocks, timer, interrupts, linker script of a chip family
rts_core_<processor>        vectors, start-up, context switch of a processor family
rts_sources                 the Ada library, the tasking kernel, the console
rts_builtins                routines the compiler calls (LLVM's compiler-rt)
rts_unwind                  finds the handler of an exception (LLVM's libunwind); only for embedded
families/*.toml             what the generator needs to know about a family
```

Only a leaf is compiled; the others are sources. A unit is taken from the first directory that has it, in the order of the list above, so a chip can replace a unit of the common part.

| Tool | Purpose |
|---|---|
| `tools/gen_leaves.py [--check]` | writes `leaves/` from `families/`, after each change there or in the file lists |
| `tools/rts.py run LEAF TEST` | builds a runtime with a program of `tests/`, runs it in a simulator and checks what it wrote |
| `tools/test_all.py [FAMILY...]` | the same for all crates and tests of a family; what CI runs |
| `tools/board.py [BOARD...]` | builds the tests as images for real boards, with the result on the LED; see [boards/](boards/) |
| `tools/uf2.py IMAGE` | makes the file to copy to an RP2040 or RP2350 board |
| `tools/teensy_hex.py IMAGE` | checks a program for a Teensy board and makes the file for its loader |
| `tools/prove.py` | runs GNATprove on the units of `proof/projects.toml`, and on the small applications in `proof_clients/`; `proof/unproved.txt` lists the checks that are still open |
| `tools/check_closure.py ADALIB` | finds units and symbols that a runtime lacks |
| `tools/esp_image.py --chip CHIP ELF IMAGE` | makes the flash image for a chip of Espressif |
| `tools/provenance.py` | checks `provenance.csv`, which names the origin of each file that others wrote |

## Licence

GPL 3 with the [GCC Runtime Library Exception](COPYING.RUNTIME), so programs may have any licence. The support routines in `rts_builtins` and `rts_unwind` are under Apache 2.0 with the LLVM exception.
