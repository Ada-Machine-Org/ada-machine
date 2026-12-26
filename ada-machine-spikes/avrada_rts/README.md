# AVR-Ada runtime system
Minimal Run Time System (RTS) for AVR 8bit Controllers

## This is a modified version (Ada Machine fork)

This directory is a modified copy of
[RREE/AVRAda_RTS](https://github.com/RREE/AVRAda_RTS) release 2.0.1,
imported unmodified on 2026-07-20 and changed for the Ada Machine project
since. Changes against 2.0.1:

| Date | Files | Change |
|---|---|---|
| 2026-07-20, 2026-07-22 | `alire.toml` | also accepts `gnat_avr_elf` ^15.1 (builds with 15.3.1); no C config header |
| 2026-07-20 | `avr_tool_options.gpr` | default build profile `Production` (size) instead of `Debug` |
| 2026-07-20 | `gnat/s-arit64.ads`, `.adb` (added) | 64-bit arithmetic support, taken from GCC 9's GNAT runtime |
| 2026-07-20, 2026-07-23 | `gnat/a-except.adb` | `Last_Chance_Handler` reports through `Console_FIFO` and parks instead of resetting |
| 2026-07-23 | `gnat/console_fifo.ads`, `.adb` (added), `alire.toml` | the diagnostic-console RAM FIFO (Ada Machine README §10.3) |
| 2026-10-07 | `avrada_rts.gpr` | no `-gnatet=` under GNATprove (race on `ada_target_properties`) |
| 2026-12-25 | `gnat/system.ads`; `gnat/a-caldel.ads` (removed) | `pragma Restrictions (No_Delay)`: this runtime has no tick |
| 2026-12-25 | `gnat/s-secsta.ads`, `.adb`, `gnat/s-memory.adb` | GNAT-LLVM portability: `SS_Allocate`'s `Alignment` parameter, `free` as a C import |
| 2026-12-25 | `COPYING3`, `COPYING` (added), `alire.toml` | licence texts and a licence entry matching the files |
| 2026-12-26 | `gnat/s-gccbui.ads`, `gnat/s-gccbui.adb` (added) | `nop`, `sei`, `cli`, `sleep`, `wdr`, `swap` as inline assembler instead of `__builtin_avr_*` (GNAT-LLVM); the remaining builtins stay GCC-only |

The modified Ada files say so in a comment below their header.

### Licences

The files carry their own notices; this directory contains the texts they
refer to:

- most GNAT runtime files: GPL version 3 or later with the GCC Runtime
  Library Exception 3.1 (`COPYING3`, `COPYING.RUNTIME`);
- `a-chlat9.ads`, `gnat.ads`, `s-maccod.ads`, `s-stoele.ads/.adb`,
  `s-unstyp.ads`: GPL version 2 or later with the older GNAT exception
  (`COPYING`; the exception is stated in each file);
- `asm/asmdef.h`, `asm/macros.inc`, `asm/sectionname.h`: 3-clause BSD, from
  avr-libc (text in each file);
- the specifications derived from the Ada Reference Manual may be copied
  and modified freely, as their headers say.

`alire.toml` lists `GPL-3.0-or-later WITH GCC-exception-3.1 AND
GPL-2.0-or-later AND BSD-3-Clause`: Alire's SPDX list has no ID for the GNAT
exception, so it is left out there, which understates, not overstates, what
the GPL-2 files permit.

## Usage

Edit your `alire.toml` file in your application crate and add the following elements:
- Add `avrada_rts` in the dependency list and set some configuration values,
i.e. the actual MCU in your project and the clock frequency.  The
typical Arduino boards have an atmeg328p running at 16MHz.  The
secondary stack permits some fancy Ada constructs like returning
unconstrained strings or class values.  The generated AVR object code
requires quite some space, however.  The reserved stack space are 63
bytes per default. If you generate bigger objects you can increase the
stack with the configuration value of `Sec_Stack_Size`.
```toml
   [configuration.values]
   avrada_rts.AVR_MCU = "atmega328p"
   avrada_rts.Clock_Frequency = 16000000
   avrada_rts.Sec_Stack_Size = 100
   
   [[depends-on]]
   avrada_rts = "*"
   ```

Then edit your project file to add the following elements:
 - "with" the run-time project file. With this, gprbuild will compile
   the run-time before your application
   ```ada
   with "avrada_rts.gpr";
   ```
 - Specify the `Target` and `Runtime` attributes:
   ```ada
      for Target use "avr";
      for Runtime ("Ada") use AVRAda_RTS'Runtime ("Ada");
   ```

It is highly recommended to also check out the crate
[`AVRAda_MCU`](https://github.com/RREE/AVRAda_MCU).  It contains port
and bit definitions for most MCUs released in the years around 2010 -
2015.  If you use the more modern atxmega or attiny MCUs you currently
(fall 2022) have write you own.

You can control most on-chip peripherals like timers, GPIOs,
AD-converters, etc. with the routines of
[`AVRAda_Lib`](https://github.com/RREE/AVRAda_Lib).  See the examples
in [`AVRAda_Examples`](https://github.com/RREE/AVRAda_Examples).
