# Review of the nine runtime plans

For the engineer who writes the code. It says which plan to follow where two disagree, what is wrong, what must exist once, and in which order to work.

Reviewed: `sources.md builtins.md exceptions.md riscv64.md rp2.md stm32f4.md teensy.md avr.md espressif.md`, all in `<work>/plans/`.

Labels: **MEASURED** = I compiled and disassembled it for this review, or the named plan did and I say so. **READ** = found in a source file or header. **INFERRED** = my conclusion, not tested.

My compiles used `<build>/tc/llvm/bin/llvm-gcc` (GNAT-LLVM 16.1.7). Test sources: `<work>/research/critique/t/`. Nothing ran on a real chip, here or in any plan.

## 1. Decide these first

1. **Registers:** the runtime uses whole 32-bit scalar words and masks. No record types for device registers (section 3.1).
2. **riscv32 switches:** `-mm -mc`, never `-march=` for Ada (section 3.2). Then repeat the ESP32-C3 measurements.
3. **Atomics:** our units export the `__sync_*` names. Compile v6-M with `-matomics-32` and rv32imc with `-mforced-atomics` (section 2.1).
4. **RP2040 with two cores:** no plan has a complete lock design. Ship one core first (section 2.2).
5. **Square root:** all three Xtensa chips take `sqrt_softsp` and `sqrt_softdp` (section 3.4).
6. **`s-sssita`** leaves the light-tasking lists (section 2.4).
7. **Alarm on Cortex-M** becomes a unit of its own; SysTick is one implementation (section 2.3).
8. **Names:** keep the console and settings package that already exist in `<checkouts>/ada-machine/runtimes/rts_sources/machine/` (section 2.5).

## 2. Contradictions, with the choice to make

### 2.1 Names of the atomic helpers

| Plan | Says |
|---|---|
| `sources.md` 4.5 and 5 | LLVM does not call `__sync_*`; rename what `s-bbarat` exports |
| `builtins.md` 6, `espressif.md` 2 | `__sync_*`, with the switches |
| `rp2.md` 3, 8, 9 | use `-matomics-32`, but supply `__atomic_exchange_1` |
| `exceptions.md` 7 | `atomic.c` supplies `__atomic_*` |

MEASURED, for v6-M and rv32imc:

| Switch | Exchange, 1 byte | Fetch-and-add, 4 bytes |
|---|---|---|
| none | `__atomic_exchange_1` | `__atomic_fetch_add_4` |
| `-matomics-32` / `-mforced-atomics` | `__sync_lock_test_and_set_1` | `__sync_fetch_and_add_4` |

So each plan is right for its own switches. **Follow `builtins.md`.** Objects built with and without the switch must not be mixed: LLVM's own description of `atomics-32` says the two are not ABI-compatible (READ, `llvm/lib/Target/ARM/ARMFeatures.td:569-577`). C files compiled by `clang` need `-Xclang -target-feature -Xclang +atomics-32`; `rp2.md` leaves the feature out for C, which is safe only while no C file uses atomics.

8-byte atomics still call `__atomic_*_8` on every 32-bit target. No plan supplies them. State that they are unsupported, or write them once.

### 2.2 The lock on RP2040 with two cores

- `sources.md` 4.4 point 3: use a SIO hardware spinlock.
- `rp2.md` 7: MEASURED that this variant hangs after 6 acquisitions, because `Unlock` is a plain store that does not take the spinlock.
- `rp2.md` 7.2 point 1: give the function its own name. That needs a change in `s-musplo.adb`: the common file imports `__sync_lock_test_and_set_1` (READ, lines 67 and 80), and with the switch it leaves exactly this symbol undefined (MEASURED). Mark the file `patched` in the provenance table.
- `builtins.md` 6: write only if the value changes. This helps test-and-set. It does not help fetch-and-add against a plain store from the other core (INFERRED).

The general rule (INFERRED): with `-matomics-32`, atomic stores are plain `str` instructions, so **no** `__sync_*` read-modify-write protected by a spinlock is safe against a store from the other core. Options: keep the single-core body and refuse `Max_CPUs = 2` on RP2040 until the design is tested; or allow atomics between cores only through the lock package. RP2350 has exclusive instructions and is not affected.

### 2.3 Clock and alarm

- `stm32f4.md` keeps `s-bbbosu__armv7m` with a 1 kHz SysTick. `teensy.md` says not to use that file and splits the alarm into `s-bbalar`. `rp2.md` uses the chip timer without a tick.
- `stm32f4.md` 6.3 itself repairs a fault in the shared context switch, so "unchanged" does not hold.
- **Choose the `teensy.md` split**: one NVIC unit, one alarm unit per timer, SysTick as one of them. `Sys_Tick_Handler` in `s-bbcppr__armv7m.adb` must then move into the SysTick alarm unit.
- `sources.md` ties `timer32` to ARM and `timer64` to RISC-V. READ: `timer32/s-bbtime.adb` already extends a 32-bit counter to 64 bits. The choice belongs to the timer, not to the processor (assignment INFERRED from the counter widths):

| Kernel variant | Timers |
|---|---|
| `timer64` | CLINT, SYSTIMER (C3, S3), LACT (ESP32) |
| `timer32` | RP TIMER, GPT, PIT, SysTick, nRF RTC, SAMD TC, ESP8266 CCOUNT |
| own 16-bit unit | AVR |

`espressif.md` 9 writes its own CCOUNT extension for the ESP8266; `timer32` already does that.

### 2.4 Tier-1 file lists

- **`s-sssita`:** the lists for light and for light-tasking both contain it, and light-tasking also has `s-taskin`. Both define `__gnat_get_secondary_stack`. `stm32f4.md` and `teensy.md` rely on link order; `avr.md` leaves the file out. Leave it out of light-tasking everywhere.
- **`raise-gcc.c`** is in the tree but needs `tconfig.h` and `tsystem.h` (`exceptions.md` 3); `sources.md` 3 leaves both out on purpose. Add them.
- **`unwind-pe.h`** in the tree is GCC's; `exceptions.md` needs the one from gnat-llvm. They differ (READ).
- **Embedded** has no `s-memcom s-memcop s-memmov s-memset s-memtyp`, because FSF uses newlib there. We have no newlib. Add them.
- **`s-memory.adb`** for embedded wraps `malloc`; `exceptions.md` 8 has its own first-fit allocator. Take the latter, class `own`.
- `exceptions.md` 3 does not list `s-init.adb`, `adaint-xi.c` and `strlen`; `riscv64.md` 5 needed them.

### 2.5 Names, settings, directories

| Subject | Differences | Choose |
|---|---|---|
| Settings package | `Rts_Config` (existing code), `RP2040_Runtime_Config`, `MPFS_Runtime_Config` | `Rts_Config` |
| Console size | `Console_Size` + `Console_Input_Size` (existing), `Console_Buffer_Size` (rp2), `Console_FIFO` (stm32f4, avr) | existing names |
| Default size | 1024 (stm32f4), 0 (avr) | 1024, AVR 0 |
| Console symbol | `_SEGGER_RTT` (existing), `__console_fifo` (rp2 test scripts) | `_SEGGER_RTT` |
| After a reset | rp2: section not cleared, crash text survives. Existing: initialised in `.data`, text is lost | open, see below |
| Index on AVR | 8 bits (avr), 16 bits (existing, with interrupts masked) | keep 16 bits; correct because of the mask |
| Directories | `runtimes/rts_sources, rts_core_*, rts_support_*, <profile>_<chip>` (most) against `runtimes/arm/cortex-m/...` (teensy) | the first |
| Flash size in the linker script | `-L ld/flash-N` (rp2), `--defsym` (stm32f4) | `--defsym`; `RTS-GUIDE.md` 7.1 forbids the directories |
| Triples | `riscv32-none-elf`, `-unknown-elf`, `-unknown-none-elf`; the same for xtensa and avr | one per architecture, in one file |

Crash text that survives a reset is useful on boards without a debug probe. It needs a separate section, a magic word and a check at start. That is a change to the existing `s-conblo`, so make it once for all chips or not at all.

### 2.6 Start sources and versions

- **bb-runtimes:** `sources.md` and `riscv64.md` use master 854b50e; the others cite the restructuring branch ba6bcc9. Pin one. `sources.md` 4.1 gives the reason for master (fixes that exist only there).
- **RP2040 and RP2350:** `sources.md` 6 starts from AdaCore files and says nothing exists for RP2350. `rp2.md` 2 starts from commit 6acbfc8 of the community fork, which has RP2350 and avoids deadlocks. Follow `rp2.md`.
- **GNARL common files:** `espressif.md` says they exist only in installed toolchains. `sources.md` 1 names their public sources. Follow `sources.md`.
- **avr-libc:** 490384175 (`builtins.md`) against 86f504ec (`avr.md`). Use the first; its library was tested.

### 2.7 Embedded and exceptions

- **Icicle kit in QEMU:** `exceptions.md` had no complete run and falls back to `virt`. `riscv64.md` 2 runs it, exceptions included, with `-device loader`. Follow `riscv64.md`.
- **`--target2=abs`** is required on Arm (`exceptions.md` 5, MEASURED there). The linker switch lists of `rp2.md`, `stm32f4.md` and `teensy.md` do not have it.
- **`.eh_frame`:** `rp2.md` links it in all profiles; `exceptions.md` discards it in light and light-tasking. Discard it.
- **Stack sizes do not fit together.** `exceptions.md`: 4 KB Cortex-M, 8 KB rv32, 16 KB rv64. `sources.md`: `param32` 4 KiB, `param64` 2 MiB. A raise needs about 4.4 KB on rv32, so the C3 with `param32` overflows. `rp2.md`: 2 KB for core 0, too little for embedded, where one raise takes about 1.5 KB. An overflow is silent. Set defaults per profile and architecture in one table.

### 2.8 One RISC-V core for U54 and ESP32-C3

`riscv64.md` 8 changes `s-bbcpsp`, saves `fcsr` and has one trap handler. `espressif.md` 8.2 replaces the cause dispatch, since the C3 has no CLINT or PLIC. Write one core with a dispatch procedure supplied by the chip crate. The handler must assemble for 32 bits without an FPU as well.

`riscv64.md` 9 point 3 also finds a lost wake-up in **common** two-core kernel code. `rp2.md` does not mention it. Run the same token test on RP2350.

### 2.9 AVR

- **Memory functions:** `builtins.md` 7 puts avr-libc assembler in `rts_builtins`; `avr.md` uses the Ada bodies `s-mem*.adb`. Two definitions will clash. Use the assembler.
- **`__mulsi3` on avrtiny:** `avr.md` says it does not assemble. MEASURED: it does with the headers and patched file of `builtins.md` (`research/builtins/keep/mac/avrtiny.h`, `patched/lib1funcs.S`), 80 bytes. ATtiny10 needs it (MEASURED).
- **One library for avrxmega3:** the flash window is at 0x8000 on ATtiny 0/1/2 and 0x4000 on megaAVR 0, while the header fixes 0x8000. This does no harm: `lib1funcs.S` uses only the avrtiny constant and `fp_powser.S` reads with `lpm` (READ). The **linker script** must differ.

### 2.10 Interrupt numbers in `Ada.Interrupts.Names`

Cortex-M: IRQ number. AVR: vector number. RISC-V U54: PLIC source. Espressif: source + 1, although `espressif.md` says names equal the vendor's documentation. The names may; the values do not. Write this rule once in `RTS-GUIDE.md`.

## 3. Wrong facts and claims that do not hold

### 3.1 `Volatile_Full_Access` on the type is not enough

`stm32f4.md` 6.1 says: put the aspect on the type and it works. MEASURED on Cortex-M4 at `-O2`, aspect on the type, `Size => 32`:

| Record | Aggregate | One component |
|---|---|---|
| fields reach bit 0..7 and bit 31, gap in the middle | one `str` | one `ldr`, one `str` |
| upper bits unnamed | `strb`, `strb`, `strh` | `ldrh`, `strh` |
| lower byte unnamed | four `strb` | four `ldrb`, four `strb` |
| record inside a record, `N.I.X := V` | not tested | **assignment is lost** |

- The proposed fix for `AIRCR` in `s-bbcppr__armv7m.adb:216` does work for that one type: MEASURED on a copy of its layout, one `str`. It works because its fields happen to reach both ends of the word.
- `rp2.md` 4, `riscv64.md` 4.2 and `exceptions.md` 7 describe other cases of the same defect.
- User drivers from SVD files are hit too, so the compiler needs the fix. The runtime must not depend on it.
- The Teensy prototype ran with the unrepaired `AIRCR` and without `stm32f4.md` 6.2 to 6.4. Repeat it after the repair.

### 3.2 `-march` on riscv32 does nothing

MEASURED: `llvm-gcc -march=rv32imc` gives `rv32i` code that calls `__mulsi3`. `-mm -mc` gives `mul` and compressed code. `exceptions.md` 4 is right.

- `espressif.md` 2 recommends the ignored switch. Its C3 results are valid for plain rv32i only; sizes and timing will change.
- `sources.md` 5, row light32, has the same mistake; its list of undefined symbols contains `__mulsi3` for that reason.
- `-mcpu=esp32c3` is not known to this compiler (MEASURED).

### 3.3 `Long_Float` on AVR has 32 bits

MEASURED for `avr` and `avr-unknown-unknown`: `Long_Float'Size` = 32, `Long_Long_Float'Size` = 64. `avr.md` 5 says 64. `builtins.md` 5.5 and `sources.md` 5 are right.

`Long_Float` therefore uses the small avr-libc functions, and its elementary functions are possible. Only `Long_Long_Float` needs 64-bit soft float. `avr.md` compiled with warnings off, which hid this; `sources.md` reports `interfac.ads`, `s-valflt` and `s-lidosq` failing. AVR needs its own `interfac.ads`.

### 3.4 Square root table is incomplete

`sources.md` has no row for ESP32, ESP32-S3, ESP8266, Teensy 3.2 or SAMD21. ESP32 and S3 have a single-precision FPU, so a reader would choose `sqrt_hardsp`. MEASURED: on ESP32-S3 and ESP8266 `__builtin_sqrtf` and `__builtin_sqrt` call `sqrtf` and `sqrt`, so the function would call itself for ever. The ESP32 object could not be disassembled; treat it alike. All five chips take both soft versions.

### 3.5 Hardware facts

- **ESP32-C3 timer-group watchdog (READ):** `espressif.md` 6 clears the configuration register, "same addresses" as on the S3. On the C3 a change takes effect only after bit 22 (`wdt_conf_update_en`) is written: ESP-IDF 30aaf64, `components/hal/esp32c3/include/hal/mwdt_ll.h`. Without it the watchdog may stay on (INFERRED). QEMU will not show this.
- **PLIC sources of the U54:** `sources.md` 6 says 185. READ: 186, HSS `mss_plic.h:457`, and `Interrupt_Range` in `s-bbpara__polarfiresoc.ads:58`. `s-bbbopa__polarfiresoc.ads:81` has the wrong 185. `riscv64.md` is right.
- **AVR devices:** GCC 16.1 knows 207 ATmega and ATtiny. `avr.md` has 195 and does not say why eight are missing: **attiny3214, 416auto, 424, 426, 427, 824, 826, 827**. `builtins.md` 5.2 reports that clang does not know them. "All ATtiny" needs them in `AVRDevices.td`. The other four (attiny11, 12, 15, 28) have no RAM.
- `avr.md` device table: architecture, RAM start and flash size of all 195 agree with GCC's `avr-mcus.def` (READ, script).

### 3.6 Register and interrupt sample

| Family | Compared with | Result |
|---|---|---|
| RP2040, RP2350 | pico-sdk headers | addresses, reset bits, IRQs, clock offsets correct |
| STM32F401/405/407/411/446 | CMSIS `cmsis-device-f4` 8c79dcf | highest IRQ 84/81/81/85/96 and about 30 common IRQs correct |
| i.MX RT1062 | SVD | GPT1 100, GPT2 101, WDOG, RTWDOG, CCM, DCDC, IOMUXC_GPR correct |
| K20, K64, K66 | SVD | PIT 68-71 / 48-51 / 48-51, highest IRQ 91/85/99, base addresses correct |
| nRF52840, nRF52833 | SVD | RTC0/1/2 = 11/17/36, 3 priority bits correct |
| SAMD51, SAMD21 | SVD | TC0 107 at 0x40003800; TC4 19 at 0x42003000 correct |
| PolarFire | HSS `mss_plic.h` | sources 1 to 170 agree with `riscv64.md`; the last ones (F2M 53 up, bus error units) only by their highest number |
| ESP32, S3, C3 | ESP-IDF 30aaf64 | interrupt sources, SYSTIMER, ROM and cache addresses correct; one omission, 3.5 |
| AVR | avr-libc headers | sampled timer vectors and table sizes correct |

Not compared: bit fields inside the Teensy, SAMD and nRF clock registers, PLL and flash wait states of the STM32F4, all ESP8266 registers (no official header was at hand).

## 4. Claims without a measurement or a source

- `rp2.md`: the RP2350 hang with global exclusives was seen only in the author's own monitor model.
- `stm32f4.md` 8: Cortex-M4 errata numbers 776924 and 838869 are from memory. Read the Arm notice.
- `teensy.md`: no flash programming in HSRUN, the SRAM boundary rule and the watchdog timing are from memory.
- `rp2.md` marks compiler-rt on its chips as INFERRED. `builtins.md` has MEASURED it. Closed.
- `embedded` was never built for RP2040, RP2350, STM32F4, Teensy or the C3. Exceptions on M0+ ran in the environment task only.
- `light` was not built with GNAT-LLVM for RP2, STM32F4 or Teensy.
- No ESP8266 image has booted. Its ROM calls and start sequence are READ. The QEMU build for it was refused by the permission check and needs the user's decision.
- The AVR back-port C1 to C5 has not been through LLVM's own tests. Commits 3c6e3be6d and 50978096c, also wrong-code fixes, are not in it. MEASURED: the patch applies without conflict (`git apply --check`) to `<build>/llvm-work/llvm-project` at 8c928b53c, which has the Xtensa import.
- `-mno-windowed` was not tested with GNAT-LLVM.
- Emulators do not check: clocks of unpowered blocks, wait states, watchdogs, lazy FPU stacking, cache effects. Use three labels: built, tested in a simulator, tested on a board.

## 5. Code that must exist once

1. **Compiler fixes with their test programs:** full access, riscv32 `-march`, AVR C1 to C5, Xtensa tables and ESP8266 atomics. MEASURED again: fetch-and-add on ESP8266 with forced atomics stops with `Cannot select: AtomicCmpSwap`.
2. **`System.BB.Atomics`**: `__sync_*`, with bodies for one core with PRIMASK, one core with `mstatus`, and AVR with SREG. RP2040 with two cores later. Rests on the existing `System.Interrupt_Lock`.
3. **`rts_builtins`**, including `memcpy`, `memset`, `memcmp`, `strlen` where no Ada unit supplies them. Only one of the two may define a symbol.
4. **Cortex-M core:** one `s-bbcppr` for v6-M and one for v7-M and v8-M. It takes the assembler repairs that `rp2.md` 3 and `exceptions.md` 7 list separately, the `AIRCR` repair, the interrupt mask during the context switch, and the assertion in `s-bbprot.adb:118`. NVIC unit; alarm units; word access to priority registers on v6-M; fault handler that writes to the console.
5. **RISC-V core** with a dispatch procedure from the chip (section 2.8).
6. **Time arithmetic as a pure SPARK package:** extending a counter, and "is this alarm already past". Teensy, RP2, ESP32, ESP8266 and AVR each design it anew.
7. **Exceptions:** libunwind, `raise-gcc.c`, allocator, reserve for occurrences.
8. **Console and last-chance handler:** the existing `machine/` directory.
9. **Register masks:** small SPARK functions for set, clear and insert on a 32-bit word.
10. **Start-up pieces:** word-wise copy of `.data` and clearing of `.bss`, a common part of the linker script. lld needs spaces around `=` in `ORIGIN` and `LENGTH`.
11. **Image tools:** HEX (Teensy, AVR), UF2 (RP2), ESP image. `llvm-objcopy` is missing from the released compiler; `packaging/alire/make-dist.sh:103` bundles only `clang lld llvm-ar`. Add `llvm-objcopy`, `llvm-nm`, `llvm-size`, `llvm-objdump`.
12. **Test programs and result format:** tasking, protected objects, interrupts, FPU, alarm in the past, counter wrap, exceptions; one result block in RAM; one blink code (`rp2.md`: 1 = pass, 3 = fail).
13. **Checks in CI:** no function calls itself (`sqrt`, `mem*`); no byte or halfword store to device registers unless listed; undefined symbols against a list; provenance.
14. **One table of switches and triples** per architecture, one compiler version file, one table of stack defaults, one pattern for configuration checks (issue 39).

C and assembler: replace `-fno-tree-loop-distribute-patterns` by `-fno-builtin` everywhere; clang rejects the first.

## 6. Order of work

1. Compiler: AVR back-port, ESP8266 atomics, Xtensa tables, riscv32 `-march`, full access. Rebuild and bundle the LLVM tools.
2. Tier 1: import the tree with the corrected lists of 2.4, one bb-runtimes pin, provenance check.
3. `rts_builtins`, `System.BB.Atomics`, square-root selection, table of switches.
4. Existing console, last-chance handler, common test programs, CI checks.
5. Cortex-M core. `light` and `light-tasking` for STM32F4, then RP2040 and RP2350 with one core.
6. RISC-V core. U54 first (its tests already run in QEMU), then ESP32-C3; repeat the C3 measurements with `-mm -mc`.
7. AVR `light` for all devices, then `light-tasking` from 4 KB. This depends only on steps 1 to 4 and can run beside 5 and 6.
8. `embedded`: M4, M33, rv64, rv32. Set stack defaults from measured use.
9. Xtensa: ESP32-S3, ESP32, then ESP8266 (`light` first).
10. nRF52, Teensy 4, Teensy 3.
11. Two cores: RP2350, U54, and RP2040 last; then SAMD51 and SAMD21.

If time runs short, steps 1 to 7 cover `light` and `light-tasking` for most of the required targets; the required ESP8266, ESP32 and ESP32-S3 come only with step 9. Move step 9 before step 8 if breadth matters more than exceptions.

## 7. Licences and data protection

- AVR: avr-libc is BSD-style, GCC parts are GPL-3 with the runtime exception. Take no file from old avrada_rts marked GPL-2 (`avr.md` 11).
- DSGVO: the source snapshots contain names and mail addresses of maintainers in copyright lines and commit data. These are public and copyright lines must stay. Do not copy commit author lists into `provenance.csv`; a commit id is enough. No other personal data was seen.
