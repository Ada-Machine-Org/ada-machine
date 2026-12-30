# Adding a chip family

[families/stm32f4.toml](../families/stm32f4.toml), [rts_support_stm32f4](../rts_support_stm32f4) and [rts_core_cortexm](../rts_core_cortexm) are the example to follow. The studies that preceded each port, with sources and measurements, are in [porting/](porting/).

## What a family consists of

1. `families/<family>.toml`: architecture (a table of `families/arch.toml`), profiles, source directories, variables, linker symbols, simulator. The generator [tools/gen_leaves.py](../tools/gen_leaves.py) turns it into one crate per profile; its comments and `families/common.toml` explain the keys.
2. `rts_support_<family>/`: `src/` for all profiles, `tasking/` for the kernel, `ld/` for the linker script, `alire.toml` and `<crate>.gpr` like the others.
3. If the processor is new, `rts_core_<processor>/`: start-up, vectors or trap entry, `System.Interrupt_Lock`, `System.Machine_Reset`, `System.Faults`, and `System.BB.CPU_Primitives` for the kernel.

## What each part has to provide

| Unit or symbol | From | Meaning |
|---|---|---|
| `System.Interrupt_Lock` (body) | core | masks interrupts for a few instructions; used by the console |
| `System.Machine_Reset` (body) | core | `Stop`: restart if `Rts_Config.Restart_On_Fault`, else halt with the console readable |
| `__gnat_clock_init` (weak) | support | clocks; called after `.data` and `.bss` are ready and before `main` |
| `__chip_early_init` (weak) | support | assembler before memory is ready: watchdog, boot loader state |
| `__gnat_main_done` | core or `s-maidon.adb` | what follows the main program |
| `System.BB.Parameters` | support | `Clock_Frequency`, `Ticks_Per_Second`, interrupt range, stack sizes from `Rts_Config` |
| `System.BB.Alarm` (body) | core or support | the one timer of the kernel; the spec is that of the core |
| `System.BB.Board_Support` (body) | core | interrupt controller |
| `Ada.Interrupts.Names` | support | generated from the vendor's description where one exists |

`Rts_Config` has all settings under the same names for every crate; `Rts_Config.Cfg.<Literal>` are the literals of its enumerations.

## The embedded profile

It needs what `light_tasking` needs, and `embedded` in `profiles` of the family file. The generator adds [rts_unwind](../rts_unwind) and the units of `rts_sources/machine_embedded`. The linker script has to have:

- `__heap_start` and `__heap_end`. They may be equal; the program then has no heap, but exceptions still work.
- on Arm: `.ARM.extab`, then `.ARM.exidx` between `__exidx_start` and `__exidx_end`, in memory that is read like any other. `ld/cortexm-sections.ld` does it.
- elsewhere: `.eh_frame_hdr`, `.eh_frame` and `.gcc_except_table`, in memory that is read like any other. The symbols around them come from `rts_unwind/ld`. Do not write `KEEP` around them, or nothing can be left out of the image.

Default stacks, for the main program and for each task: 8 KB on Cortex-M and 32-bit RISC-V, 16 KB on 64-bit RISC-V, because one `raise` takes 1.5 to 6 KB. An Xtensa chip needs the call0 ABI. Assembler needs no tables: the search for a handler ends there, and the last chance handler follows.

## Rules

- No unit touches a UART. Output is `System.Console`, that is, memory.
- Registers are whole words: `Interfaces.Unsigned_32` objects with `Volatile, Import, Address`, and masks. No records with component clauses over registers unless they have `Volatile_Full_Access`.
- What the vendor's manual limits (frequency, divider, size) is a `pragma Compile_Time_Error`, so that a wrong setting does not compile. Waiting for hardware ends after a time.
- Our own units are in SPARK wherever that is possible: `SPARK_Mode`, `Global`, `Always_Terminates`. Nothing is assumed or justified away.
- The stacks are at the start of the memory. The heap is what is left at the end: `__heap_start`, `__heap_end`.
- `runtime.*.lst` may name only units that are needed, and the compiler sees every file of a directory that is on the search path. A unit for some profiles only needs a directory of its own.
- Each file of others keeps its header and gets a row in `provenance.csv`. Each of ours begins with an SPDX line and, if it is derived, says from what.
- Comments say what the next reader needs, in short sentences. No reports about the work.

## Checking

```bash
tools/gen_leaves.py && tools/rts.py lib light_tasking_stm32f4
```

```bash
tools/check_closure.py out/light_tasking_stm32f4/runtime/adalib
```

```bash
tools/rts.py run light_tasking_stm32f4 tasking
```

All tests that `tools/test_all.py` finds for a runtime have to pass ([PROFILES.md](PROFILES.md) says what they check); a directory `tests/<test>/<family>` or `<core>` holds what differs. A test for some families only names them in its `test.toml` (`families`). The result goes into [STATUS.md](STATUS.md): built, passed in a simulator, passed on a board. A page `docs/chips/<family>.md` tells users about boards, settings, flashing and limits.
