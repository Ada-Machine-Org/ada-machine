# RP2040 and RP2350: plan for the GNAT-LLVM runtimes

For the engineer who writes `runtimes/` on branch `rts`.

Labels used throughout:

- **MEASURED**: I compiled or ran it here. Where an emulator was involved, that is said; no real board was used.
- **READ**: taken from source code, not executed.
- **INFERRED**: my conclusion, not checked.
- **MEMORY**: from general knowledge of the datasheets, which I could not open. Check it before relying on it.

Path abbreviations:

| Short | Path |
|---|---|
| `S` | `<work>` |
| `R` | `S/research/rp2` (my clones and work files) |
| `CBR` | `R/cbr`, damaki/community-bb-runtimes, commit `6acbfc8d776d464b9362c625cf79b9c100a2e3c1` |
| `BBR` | `S/up/bbr`, AdaCore bb-runtimes, branch release/bb-runtimes-restructuring, commit `ba6bcc9788958ef358bb0caa734966e113ddebc8` |
| `SDK` | `R/pico-sdk`, 2.3.1, commit `079c6f39023649b154152db30f1d781e884879bc` |
| `FSF` | `<build>/tc/arm/arm-eabi/lib/gnat`, the FSF GNAT 16.1 runtimes |
| `PICO` | `<checkouts>/ada-machine/rts-spikes/rts_support_pico`, branch `rts`, HEAD `20e2408` |

## 1. Result in short

1. Start from **damaki's sources (`CBR`)** for both chips, not from AdaCore's. AdaCore has no RP2350 at all, and its RP2040 SMP variant deadlocks (MEASURED, section 7).
2. The kernel compiles with GNAT-LLVM and **runs in emulators** (MEASURED). Tasks, a protected object, an entry, `delay until` and RAM FIFO read-back passed in these three configurations:

   | Image | Cores | Emulator | Result |
   |---|---|---|---|
   | `R/work/llt/b41/app/main.elf`, RP2040 | 1 | rp2040js 1.4.4 and rp2350js 2.0.1 | PASS text in the FIFO, 60 ms |
   | `R/work/llt/b40/app/main.elf`, RP2040 | 2 | rp2350js 2.0.1, corrected | 700 ms, 64185 protected calls, no hang |
   | `R/work/llt/b50/app/main.elf`, RP2350 | 2 | rp2350js 2.0.1, corrected, through the bundled boot ROM | PASS text (40 ms run); 800 ms, 73342 protected calls, no hang |

   These are damaki's **light-tasking** runtimes with the changes in section 3. The libraries came partly from **GCC's libgcc**, which the product may not use (section 9). `light` and `embedded` were not built with GNAT-LLVM. A one-core RP2350 image was not run.
3. **GNAT-LLVM generates wrong code for `Volatile_Full_Access` registers** (MEASURED, section 4). Hardware registers must be written as whole 32-bit words until that is fixed. This applies to every chip in the project, not only these two.
4. The missing `clk_peri` is one of a group: `clk_usb`, `clk_adc` and `clk_rtc` are selected but never enabled either, in all three code bases (section 5).
5. No emulator models clock enables, resets or ticks. The harness must check them itself (section 11), and each runtime stays "simulator-tested" until it has run on a board.

## 2. Sources compared

| | FSF 16.1 | AdaCore `BBR` | damaki `CBR` 16.1.0 | project `PICO` |
|---|---|---|---|---|
| RP2040 | light-tasking, embedded, each also `-smp` | light-tasking, embedded | light, light_tasking, embedded | light-tasking, never run (issue 41) |
| RP2350 | none | none | light, light_tasking, embedded (Arm) | older copy of damaki's units in `src-rp2350` |
| `light` profile | none | none | yes | no |
| SMP | separate runtime | separate runtime | `Max_CPUs` knob | no |
| SMP lock | interrupts masked only | same | SIO spinlock 31 on RP2040; LDREX/STREX on RP2350 | n/a |
| Clock enables | missing | missing | missing | missing |
| Console | UART/semihosting | UART/semihosting | None, semihosting or RTT | semihosting |

Licences: `BBR`, `CBR` and FSF are GPL-3.0-or-later WITH GCC-exception-3.1. `SDK` is BSD-3-Clause. Both emulators are MIT.

**Upstream reports.** `CBR/LLM_POLICY.md` (READ) forbids LLM-written runtime code, documentation, issue bodies and PR descriptions in damaki's repository. It allows using an LLM to find bugs if a person verifies the bug, writes in their own words, and discloses the use. So the maintainer has to report the defects below himself. Nothing was posted. The GPL permits taking the code.

## 3. What had to change for GNAT-LLVM (MEASURED)

| Place in damaki's sources | Problem | Change |
|---|---|---|
| RP2040 `gnarl/s-bbcppr.adb` | `msr BASEPRI` rejected on thumbv6m | Remove from the ARMv6-M build |
| same, line 266 | `orr r0,r0,r1` rejected | `orrs r0,r0,r1` |
| RP2040 `gnarl/s-bcpcst.adb`, line 108 | `lsl r0, #2` rejected | `lsls r0, r0, #2` |
| RP2350 `start-rom.S`, line 129 | `mrc p7,#1,r15,c0,c0,#0` rejected | `mrc p7,#1,apsr_nzcv,c0,c0,#0` |
| RP2350 `gnat/i-rp2350-*.ads` | pragma on record components gives byte accesses | whole-word registers (section 4) |
| both `gnarl/s-bbsumu.adb`, `Reset_Core1` | FRCE_OFF aggregate lost or split into bytes; core 1 is never reset and the wait loop hangs | whole-word access (section 7) |
| RP2350 `gnarl/s-bbcppr.adb` | `ACTLR.EXTEXCLALL` never set | set it on each core (section 7) |
| RP2040, every `Atomic` object | becomes a call to `__atomic_load_4` and so on | switch `-matomics-32` |
| RP2040 test-and-set | becomes a call to `__atomic_exchange_1` | supply it (section 9) |

RP2350 kernel units need no assembler changes; only `start-rom.S` does. `ld.lld` accepts damaki's `common-ROM.ld`, but needs spaces around `=` in `ORIGIN = ...` and `LENGTH = ...`.

`clang` prints "not a recognized feature" for `+little-endian`, `+thumb` and `+float-abi=soft`. The images above ran regardless.

## 4. Compiler defect: `Volatile_Full_Access` (MEASURED)

Compiler: `<build>/tc/llvm/bin/llvm-gcc` ("16 (for GNAT 16.1.0)", LLVM 21.1.8). I did not test any newer build of the project's branches. Reproducers are in `R/work/compiler-repro/`.

| Form of the declaration | Operation | GNAT-LLVM | GCC 16.1 |
|---|---|---|---|
| Aspect on the register **type**, scalar field | write field, aggregate | correct, one word | not run |
| Aspect on the type, field is itself a **record** | write one component of it | **write is lost** | correct |
| Aspect on the type, field is an **Unchecked_Union** | write component | **write is lost** | correct |
| same | aggregate | **that field becomes 0** | correct |
| **Pragma on the component** of the peripheral record (damaki's RP2350 files), fields on byte boundaries | read, write, aggregate | **byte and halfword accesses**, several per operation | one word access |

- The first four rows were compiled for thumbv6m and executed in rp2040js at `-O0` and `-O2` and the resulting memory compared (`v_*.ad?`, `run.c`, `r.cjs`). The last row was compiled for thumbv8m.main and read from the disassembly (`ga.ads` fails, `gd.ads` is the working type-aspect form).
- Size of the effect: damaki's RP2350 `setup_clocks.adb` contains 56 byte or halfword stores with GNAT-LLVM and none with GCC.
- Why it matters: MEMORY, RP2 peripheral buses replicate a narrow write across the whole 32-bit register, so a byte store corrupts the other fields. The emulators do not necessarily show this.

**Rule for the runtime:** do not use SVD record types. Declare each register as an `Unsigned_32` object with `Volatile, Import, Address`, and use named masks. Use the set/clear/xor aliases (+0x2000 / +0x3000 / +0x1000) for single bits. This avoids the defect, and the mask functions can be proved in SPARK. Bring the reproducers to the compiler branch as a regression test: a runtime that avoids the pattern does not protect users' own drivers.

## 5. Clocks and start-up defects

### 5.1 Defects (READ in all named code bases)

| Defect | FSF/AdaCore | damaki | project | Fix |
|---|---|---|---|---|
| `clk_peri` never configured: UART and SPI have no clock | yes | yes | yes | write AUXSRC=clk_sys, then ENABLE (bit 11) |
| `clk_usb`, `clk_adc`, `clk_rtc` get source and divider but no ENABLE | yes | yes | yes | set bit 11 |
| `clk_hstx` missing (RP2350) | n/a | yes | yes | leave off, document it |
| RESUS enabled; the SDK turns it off | yes | yes | yes | write 0 |
| PLLs not reset before set-up (damaki's RP2350 only releases them) | yes | yes | yes | reset, release, configure |
| Watchdog tick set before `clk_ref` is switched | yes | RP2040 yes | yes | set ticks last |
| Without a crystal, ROSC is taken as 12 MHz | yes | yes | yes | drop this option (D5) |

The interrupt number, alarm and tick handling for TIMER1 in damaki's RP2350 board unit looked right on reading, but only TIMER0 was run.

### 5.2 Sequence for both chips

1. **Reset handler, core 0.** RP2350 only: set `MSPLIM := 0` first. Set CPACR (section 6). RP2350: initialise the RCP canary if it is not set (`mrc p7,#1,apsr_nzcv,c0,c0,#0`; if N is clear, two `mcrr p7,#8,...` and `sev`), as damaki does.
2. If `SIO.CPUID` (0xD0000000) is not 0, return to the boot ROM's wait loop (keep damaki's code).
3. Put peripherals into reset, except IO_QSPI, PADS_QSPI, PLL_USB, USBCTRL, SYSCFG, PLL_SYS (list from SDK start-up). This removes state left by a warm reset or a debugger.
4. Copy `.data`, clear `.bss`.
5. Release the SIO spinlock used by the runtime (write any value to 0xD000017C, RP2040). A lock held during a warm reset otherwise stays held.
6. Clocks, in this order:
   1. `CLK_SYS_RESUS_CTRL := 0`.
   2. XOSC: range 1–15 MHz, start-up delay `((XOSC_Hz/1000 + 128) / 256) * Multiplier`, enable, wait for STABLE.
   3. `clk_sys` source := `clk_ref`, wait for SELECTED. `clk_ref` source := 0, wait.
   4. PLL_SYS, then PLL_USB: reset, release and wait for RESET_DONE, set REFDIV and FBDIV, clear PD and VCOPD, wait for LOCK, set PRIM, clear POSTDIVPD.
   5. `clk_ref` := XOSC. `clk_sys` := PLL_SYS through AUXSRC, then SRC.
   6. `clk_usb` and `clk_adc` := PLL_USB, ENABLE. `clk_rtc` := PLL_USB / 1024, ENABLE (RP2040).
   7. `clk_peri` := `clk_sys`, ENABLE.
   8. Ticks: RP2040 `WATCHDOG.TICK := 1<<9 | XOSC_MHz`. RP2350 `TICKS.TIMER0_CYCLES`, then CTRL.ENABLE; the same for TIMER1 and WATCHDOG, so that drivers find them running.
7. Release from reset only what the runtime uses: the timer. Drivers release their own peripheral. Wait for RESET_DONE.
8. Call `main`.

### 5.3 PLL values

| Chip | XOSC | PLL_SYS | PLL_USB |
|---|---|---|---|
| RP2040 | 12 MHz | FBDIV 125, dividers 6 and 2: 125 MHz | FBDIV 40, 5 and 2: 48 MHz |
| RP2350 | 12 MHz | FBDIV 125, dividers 5 and 2: 150 MHz | same |

### 5.4 Register addresses (READ, `SDK/src/rp20*/hardware_regs`)

| Block | RP2040 | RP2350 |
|---|---|---|
| RESETS (RESET +0, DONE +8) | 0x4000C000 | 0x40020000 |
| CLOCKS | 0x40008000 | 0x40010000 |
| - REF_CTRL / SYS_CTRL / PERI_CTRL | +0x30 / +0x3C / +0x48 | the same |
| - USB_CTRL / ADC_CTRL | +0x54 / +0x60 | +0x60 / +0x6C |
| - RTC_CTRL (RP2040), HSTX_CTRL (RP2350) | +0x6C | +0x54 |
| - SYS_RESUS_CTRL | +0x78 | +0x84 |
| PSM (FRCE_OFF +4) | 0x40010000, PROC1 bit 16 | 0x40018000, PROC1 bit 24 |
| XOSC | 0x40024000 | 0x40048000 |
| PLL_SYS / PLL_USB | 0x40028000 / 0x4002C000 | 0x40050000 / 0x40058000 |
| TIMER | 0x40054000 | TIMER0 0x400B0000, TIMER1 0x400B8000 |
| - ALARM3 / TIMERAWH / TIMERAWL | +0x1C / +0x24 / +0x28 | the same |
| - INTR / INTE / INTF | +0x34 / +0x38 / +0x3C | +0x3C / +0x40 / +0x44 |
| Tick | WATCHDOG 0x40058000 +0x2C | TICKS 0x40108000, TIMER0 CTRL +0x18, CYCLES +0x1C |
| ROSC | 0x40060000 | 0x400E8000 |
| SIO | 0xD0000000 | the same |

The `clocks.h` offsets for USB, ADC and RTC/HSTX differ between the chips: do not share one constants file.

RESETS bits:

| | TIMER | PLL_SYS | PLL_USB | SYSCFG | PADS_QSPI | IO_QSPI | USBCTRL | UART0 |
|---|---|---|---|---|---|---|---|---|
| RP2040 | 21 | 12 | 13 | 18 | 9 | 6 | 24 | 22 |
| RP2350 | 23, 24 | 14 | 15 | 20 | 10 | 7 | 28 | 26 |

SIO: CPUID 0x00, FIFO_ST 0x50, FIFO_WR 0x54, FIFO_RD 0x58, SPINLOCK31 0x17C; RP2350 doorbells OUT_SET 0x180, OUT_CLR 0x184, IN_SET 0x188, IN_CLR 0x18C.

### 5.5 Errata named in the SDK sources (READ)

| Erratum | Effect on the runtime |
|---|---|
| RP2040-E1 | watchdog counts twice per tick: matters to the watchdog driver only |
| RP2040-E10 | ROSC BADWRITE is unreliable: do not test it |
| RP2350-E2 | SIO writes above +0x180 can hit the spinlocks (safe: 5–7, 10–11, 18–31). The runtime uses doorbells, so it must not use hardware spinlocks on RP2350 |
| RP2350-E3 | affects the activity LED path under Arm on A2, not the runtime |
| RP2350-E10 | UF2 needs an absolute block at the end of flash (section 10) |
| RP2350-E5, E11, E14 | DMA, XIP cache, PSRAM: drivers only |

I had no datasheet, so this list covers only what the SDK mentions. Compare it with the datasheet's errata appendix.

## 6. Processor set-up

| Item | RP2040, Cortex-M0+ | RP2350, Cortex-M33 |
|---|---|---|
| Vector table alignment | 256 bytes | 512 bytes (`.p2align 9`, 16+52 entries) |
| CPACR 0xE000ED88 | none | CP10/11 (FPU), CP7 (RCP), CP4 (double-precision), CP0 (GPIO) |
| Enable per core | NVIC, VTOR, SysTick | also CPACR, ACTLR, DEMCR, FPCCR |
| Interrupt masking | PRIMASK only | BASEPRI |
| Word access only | NVIC IPR, SHPR | - |

- **CP0 and CP4:** no existing runtime enables them (READ). Enable both, as the SDK does, including its `mrc p4,#0,r0,c0,c0,#1` after enabling CP4.
- **Context switch and coprocessors:** CP4 holds state. The runtime must not use it, and two tasks may not share it unprotected. Document this.
- **Lazy stacking** (READ, and run with floating point in tasks): s16–s31 are stored below PSP only if EXC_RETURN bit 4 is 0, marked in bit 0 of the saved PSP. The `vstmdb` triggers the pending lazy save. Keep it. Add a test in which two tasks and an interrupt handler use the FPU.
- **Stack limits:** MSPLIM is 0 at entry when IMAGE_DEF gives no limit (MEASURED). Set MSPLIM per core after the stack is set up. PSPLIM per task is worthwhile: `Context_Buffer` has a free slot (READ). It needs a change in the context switch, so make it a second step. rp2350js checks limits only at exception entry, so test it in QEMU or on a board.
- **Secure state:** the boot ROM starts the image as Secure with IMAGE_DEF 0x1021. Support Secure only. damaki's non-secure option needs secure firmware that nobody here has; issue 39 forbids a setting without an implementation.
- **Faults:** the RP2350 table has no SecureFault entry, and Mem, Bus and Usage faults loop silently. Send all of them to one handler that writes PC, LR and CFSR to the FIFO and calls the last chance handler. Enable the three faults in SHCSR.
- **RP2040 interrupt priority registers:** `Install_Interrupt_Handler` writes one byte to 0xE000E400 (MEASURED, disassembly of the FSF library). ARMv6-M and the SDK allow only 32-bit accesses. Use read-modify-write of the word.
- **Interrupt priorities on RP2350:** damaki uses 2 of 15 possible levels and priorities 241–242. Moving to 241..255 changes `system.ads`; propose it as a separate step.

Interrupt numbers, for `Ada.Interrupts.Names` (vector = number + 16):

- **RP2040:** TIMER 0–3, PWM 4, USBCTRL 5, XIP 6, PIO0 7–8, PIO1 9–10, DMA 11–12, IO_BANK0 13, IO_QSPI 14, SIO_PROC0 15, SIO_PROC1 16, CLOCKS 17, SPI0 18, SPI1 19, UART0 20, UART1 21, ADC 22, I2C0 23, I2C1 24, RTC 25; 26–31 unused.
- **RP2350:** TIMER0 0–3, TIMER1 4–7, PWM 8–9, DMA 10–13, USBCTRL 14, PIO0 15–16, PIO1 17–18, PIO2 19–20, IO_BANK0 21 (NS 22), IO_QSPI 23 (NS 24), SIO_FIFO 25, SIO_BELL 26, SIO_FIFO_NS 27, SIO_BELL_NS 28, SIO_MTIMECMP 29, CLOCKS 30, SPI0 31, SPI1 32, UART0 33, UART1 34, ADC 35, I2C0 36, I2C1 37, OTP 38, TRNG 39, PROC0_CTI 40, PROC1_CTI 41, PLL_SYS 42, PLL_USB 43, POWMAN_POW 44, POWMAN_TIMER 45, spare 46–51.

**Time base:** use TIMER ALARM3 tickless at 1 MHz on both chips. Read `TIMERAWL` and let `System.BB.Time` extend it (READ: safe). If a 64-bit read is needed, read RAWH, RAWL, RAWH and repeat until both high words agree. Do not use the latched TIMELR/TIMEHR: two cores or an interrupt can mix their reads.

## 7. Two cores

It is feasible on both chips.

### 7.1 Lock defects

| Implementation | Result | Evidence |
|---|---|---|
| AdaCore/FSF: test-and-set masks interrupts only | deadlock after 57 ms, 5279 calls | MEASURED, `light-tasking-rpi-pico-smp` in rp2350js |
| damaki RP2040: unconditional exchange under spinlock 31, Unlock is a plain store | micro test hangs after 6 acquisitions | MEASURED, `R/work/img/lk.c`, `lk-plain` |
| **Store only if the old value was 0**, under spinlock 31 | 1.4 million acquisitions without a hang; the Ada image ran 700 ms | MEASURED, `lk-cond` and `b40` |
| RP2350, `EXTEXCLALL` not set | hang after 33.7 ms | MEASURED in **my own monitor model** (`excl.cjs`), built from a comment in the SDK |
| RP2350, set on both cores | 800 ms, no hang | same model |

The race in damaki's version: core A reads "locked"; core B's plain store of 0 falls between A's read and A's write; A writes 1 back. The lock then has no owner. The conditional store never writes when the lock is taken.

The RP2350 result rests on a model, not on silicon. Setting the bit is what the SDK does, and it costs nothing.

### 7.2 Changes

1. RP2040 `__atomic_exchange_1` (test-and-set):
   save PRIMASK, `cpsid i`, take SPINLOCK31, `dmb`, read, store only if 0, `dmb`, release, restore PRIMASK.
   This function is a test-and-set, not a general exchange. Give it a name of its own and call it from `System.Multiprocessors.Spin_Locks`; do not leave it published as `__atomic_exchange_1`, where other code would get wrong results.
2. RP2350: `ACTLR` (0xE000E008) bit 29 := 1 on **each** core before the first lock, then `dsb; isb`.
3. `Reset_Core1`: write the PROC1 mask to PSM FRCE_OFF as a word, wait until it reads back, write 0.
4. `ISER_Core1` is overwritten (`:= 2**IRQ`): with two interrupts on core 1 only the last stays enabled. Use `or`.
5. The copy of `IP_Core1` to the NVIC must be a loop over 32-bit words, not `memmove`.
6. Take damaki's PRIMASK save and restore in the interrupt handler; AdaCore's lacks it.
7. Core 1 start: drain the FIFO, then send 0, 0, 1, VTOR, SP, entry, and check every echo; restart on a mismatch. Mask the FIFO interrupt meanwhile.
8. Core-to-core interrupt: RP2040 the SIO FIFO (IRQ 15 and 16), RP2350 doorbell 0 (IRQ 26). Applications cannot use these when `Max_CPUs = 2`; say so in the README.
9. Core 1 stack: damaki 1024 bytes, AdaCore 2048. Use 2048 and set MSPLIM.

## 8. Files

Existing tiers are `rts_sources`, `rts_core_cortexm`, `rts_support_pico` and one leaf per runtime. Name the leaves `<profile>_rp2040` and `<profile>_rp2350`.

| Tier | Content | Source |
|---|---|---|
| `rts_sources` | shared GNAT 16.1 units: about 387 file bases in `gnat` for light-tasking, 831 for embedded, 86–92 in `gnarl` | FSF 16.1 or GNAT sources; take the lists from `FSF/light-tasking-rpi-pico-smp` and `FSF/embedded-rpi-pico-smp` |
| `rts_core_cortexm` | `s-bbcppr`, `s-bcpcst` (v6-M and v7/v8-M bodies), `s-bbcpsp`, `s-macres`, `s-sgshca`, support library (section 9) | `CBR`, corrected as in section 3 |
| `rts_support_pico/src` | `s-bbsumu`, `s-textio` (FIFO), `s-bbbosu.ads` | `CBR` |
| `rts_support_pico/src-rp2040` | `s-bbbosu.adb`, `s-bbbopa.ads`, `s-bbmcpa.ads`, `setup_clocks.adb`, `start-rom.S`, `boot2/`, `a-intnam-1/2.ads`, test-and-set | `CBR/rp2040_src` |
| `rts_support_pico/src-rp2350` | the same without boot2, plus `image_def.S.inc` | `CBR/rp2350_src`; **replace** the older copy in `PICO/src-rp2350` |
| leaf | `system.ads`, `s-bbpara.ads`, config package, `*_config_checks.ads`, `.lst`, `.gpr`, `alire.toml` | project pattern in `light_tasking_pico` |

Per profile:

- **light:** no `gnarl`. Needs `start-rom.S`, `setup_clocks`, boot2 or IMAGE_DEF, `s-textio`, the support library, `s-memory`. Do not configure a timer interrupt. damaki's `light_rp2040` and `light_rp2350` crates show the file set; I did not download or build them.
- **light-tasking:** as measured.
- **embedded:** adds exception propagation, the heap, containers. In the prototype log `<build>/proto/pico1/b1.log`, `raise-gcc.c`, `adaint-xi.c` and `newlib-bb.c` fail only because of the GCC option `-fno-tree-loop-distribute-patterns`; the units with C++ convention (`g-cppexc`, `g-cppstd`, `g-cstyin`) fail in GNAT-LLVM. Leave those three out. It also needs an unwinder and libc replacements (section 9).

### Settings (Alire configuration variables)

| Setting | Values | Note |
|---|---|---|
| `Max_CPUs` | 1, 2 | default 1 (D1) |
| `Board` | table from damaki, RP2350: pico2 4 MB, pga2350 and pico-plus 16 MB, ... | selects flash size, boot2, XOSC multiplier |
| `Flash_Size` | 2, 4, 8, 16 MB | override |
| `Boot2` (RP2040) | the variants in `CBR/rp2040_src/boot2` | the Ada images ran with `boot2-w25qxx.S` only |
| `XOSC_Frequency`, `XOSC_Startup_Delay_Mult` | default 12 MHz, 64 | 64 is the safe value for Adafruit boards |
| `PLL_Sys_*` | see 5.3 | check: VCO 750–1600 MHz (MEMORY), result matches the requested frequency |
| `Time_Base_Alarm` | 3 | offer others only when tested |
| `Interrupt_Stack_Size` | 1024 | |
| `Console_Buffer_Size` | 0 or a power of two | 0 removes the FIFO |

No setting for ROSC operation, non-secure state or a different timer until each is tested. In the leaf's checks package, use `pragma Compile_Time_Error` on flat constants for every combination that is not implemented, with one must-fail test per check.

### Compiler switches

| | RP2040 | RP2350 |
|---|---|---|
| Ada | `--target=thumbv6m-none-eabi -mcpu=cortex-m0plus -matomics-32` | `--target=thumbv8m.main-none-eabihf -mcpu=cortex-m33` |
| Assembler and C (`clang`) | the same **without** `-matomics-32`, which `clang` rejects | the same |
| Linker | `ld.lld --gc-sections -T common-ROM.ld -L ld/flash-N` | the same |

With `llvm-gnatmake`, `--target` must follow `-cargs`.

## 9. Support library instead of libgcc

Undefined symbols of the test images (MEASURED, `nm -u` over the objects):

| | RP2040 | RP2350 |
|---|---|---|
| Integer | `__aeabi_idiv`, `__aeabi_idivmod`, `__aeabi_uidivmod`, `__aeabi_lmul`, `__aeabi_ldivmod`, `__aeabi_uldivmod` | `__aeabi_ldivmod`, `__aeabi_uldivmod` |
| Memory | `__aeabi_memclr4`, `memcpy`, `memcpy4`, `memmove4` (and by INFERENCE the 8 and unsuffixed forms, `memset`, `memcmp`) | the same |
| Atomics | `__atomic_exchange_1` | none up to 4 bytes; `__atomic_load_8` and similar for 8 bytes |
| Unwinding | `__aeabi_unwind_cpp_pr0` | the same |

Beyond that list, any program using floating point needs `__aeabi_f*` and `__aeabi_d*` on RP2040, and `__aeabi_d*` on RP2350 (single-precision FPU only).

- Take these from LLVM's **compiler-rt builtins** (Apache-2.0 WITH LLVM-exception), which match LLVM 21.1.8. INFERRED: they compile for both targets; I did not try.
- RP2040: `s-bootro` exports `__aeabi_f*` through the boot ROM. It must be initialised before the first float operation, including elaboration code. compiler-rt avoids that dependency and works in every emulator. Use compiler-rt first, and offer the boot ROM as an optimisation later.
- Do not write the lock functions of `__atomic_*` for sizes of 8 bytes as plain code: they need the spinlock on RP2040 with two cores.
- `embedded`: also needs an unwinder. It is part of the common Cortex-M question, not specific to these chips.

## 10. Linker layout and image formats

| | RP2040 | RP2350 |
|---|---|---|
| Flash | 0x10000000; `.boot2` 256 bytes, then `.vectors` at 0x10000100 | 0x10000000 `.vectors`, then `.embedded_block` (within the first 4 KB, MEMORY) |
| RAM | 0x20000000, 256 KB (scratch banks to 0x20042000) | 0x20000000, 520 KB |

Order in RAM: `.data`, `.console_fifo`, `.bss`, interrupt stacks, core 0 stack (2 KB default), core 1 stack, heap.

- **FIFO:** give it a section of its own that start-up does **not** clear, so that the message of a crash survives a warm reset; check a magic word before trusting it. Export the symbol `__console_fifo`; the harness finds it in the ELF symbol table. On RP2350 with the FIFO in the RTT layout, debug probes can read it too.
- Add to the project's script, from damaki's: `.ARM.extab`, `.ARM.exidx` with `__exidx_start/end`, `.eh_frame`, `.init_array`, `.binary_info`.
- Mark time-critical code for RAM placement; damaki's `EXCLUDE_FILE` list names `libgcc.a` and `libc.a` and must be rewritten for the new library names.

**IMAGE_DEF, RP2350 Arm Secure** (MEASURED: accepted by the bundled A2 boot ROM):

`0xffffded3, 0x10210142, 0x000001ff, 0x00000000, 0xab123579`

The SDK also places an end block at the end of the image. Not needed to boot; add it later for picotool.

**UF2 for the board tests** (READ, `SDK/src/common/boot_uf2_headers/include/boot/uf2.h`): family RP2040 `0xe48bff56`, RP2350 Arm Secure `0xe48bff59`, RP2350 RISC-V `0xe48bff5a`, absolute `0xe48bff57`. For RP2350-E10 picotool adds an absolute block near the end of flash. picotool's sources were not examined. Write a small converter in the tools directory, and compare its output with picotool's once.

## 11. Test route

### 11.1 Emulators

| Emulator | Use | Remarks |
|---|---|---|
| **rp2350js 2.0.1** (npm, MIT) | main emulator, both chips, two cores | needs corrections, below |
| **rp2040js 1.4.4** (npm, MIT) | second opinion, RP2040 with one core | no core 1 and no inter-core FIFO |
| QEMU 8.2.2 `mps2-an505`/`an521` | generic M33 checks: context switch, PSPLIM | not run |
| Renode_RP2040 (matgla, MIT) | alternative for RP2040 | not run; has no clock enables or resets |
| QEMU for RP2040/RP2350 | none found in a GitHub search | |

MEASURED: a trivial image runs headless in both, and the FIFO can be read back from `mcu.sram`.

- **RP2040:** load the boot ROM, set PC to 0x10000000 (boot2). Starting through the boot ROM fails in both emulators.
- **RP2350:** loads through the bundled boot ROM, which checks IMAGE_DEF.
- Advance time through the package's clock. In rp2040js, `mcu.step()` alone leaves the clock standing still.
- Speed here: 60 ms of simulated time took 0.5 s in rp2040js and 2.5 s in rp2350js.

### 11.2 Corrections for rp2350js 2.0.1 (all MEASURED defects)

`R/work/img/shim.cjs` (from outside), `excl.cjs` (exclusive monitor), `R/work/rp2350js-2.0.1-thumb32.patch` (source):

1. RP2350 SysTick is at the wrong address; the first SysTick period is 2^24 cycles.
2. RP2040 mode: SysTick does not wake a core from WFI (rp2040js has the same fault).
3. M33: `MRS`/`MSR` of the active stack pointer use stale copies.
4. RP2350 PSM lacks bits 17–24, so core 1 cannot be reset.
5. Doorbells are missing.
6. `SBC` loses the carry when the subtrahend is 0xFFFFFFFF. Comparisons with `Time'Last` fail.
7. `LDAB` and `LDAH` read as a 32-bit word. GNAT-LLVM emits them for atomic bytes.
8. No exclusive monitor: `STREX` always succeeds.
9. NVIC priority bits read back as 0xFF instead of 0xF0, and only 3 bits take part in arbitration.

Vendor a patched copy, pinned to 2.0.1 with sha256 `406baa4fb1b072c8b795f147b05b01ec42a0945c62ea5154164b5c57d8a1f368`, and keep its MIT licence. Install with `--ignore-scripts`. It needs `uf2` 2.0.0.

### 11.3 Checks the emulators do not make

Wrap the bus access functions in the harness and fail the test when:

- a peripheral is used while its RESETS bit is set (idea in `S/up/webide/experiments/native-compiler/run-pico.mjs`; that file is **AGPL**, so write new code, or have the owner relicense it);
- UART or SPI is used without `clk_peri` ENABLE; the same for USB, ADC and RTC;
- TIMER is read while its tick is not configured;
- the NVIC IPR or SHPR of the M0+, or an APB register, is written with a byte or halfword. This check also catches the compiler defect of section 4.

### 11.4 Tests, in the order of issue 41

1. `textio_test`, `tasking_test`, `protected_test` on RP2040, one core, both emulators, in CI.
2. The same on RP2350, one core.
3. Clock and reset test with the checks above; then real UART output on a board, which shows `clk_peri`.
4. FPU in two tasks and an interrupt handler (RP2350). Nested interrupts. Two interrupts on core 1 (shows the ISER fault).
5. Lock stress with two cores, at least 1 s simulated, on both chips; must-fail control: the plain-store version has to hang.
6. Exceptions and heap for `embedded`.
7. damaki's 16 test cases in `CBR/tests/testcases` as templates (GPL).
8. UF2 images for the user's boards. Each image writes its result to the FIFO **and** blinks the LED: 1 blink = pass, 3 = fail, so that no debug probe is needed. GPIO 25 is the LED on Pico and Pico 2; the W boards have it behind the radio chip (MEMORY).

Label each runtime "build-only", "simulator-tested" or "board-tested" in its README.

## 12. What Hazard3 would add (READ in the SDK; nothing built)

- **Instruction set:** `rv32imac_zicsr_zifencei_zba_zbb_zbs_zbkb` (+ `zca_zcb_zcmp`), ABI `ilp32`. No FPU, so all floating point is in software.
- **Interrupts:** neither PLIC nor CLIC. CSRs MEIEA 0xBE0, MEIPA 0xBE1, MEIFA 0xBE2, MEIPRA 0xBE3, MEINEXT 0xBE4, MEICONTEXT 0xBE5, for 52 interrupts with 16 levels (MEMORY). A new board unit and trap entry are needed.
- **Time:** TIMER0 stays usable, or SIO MTIME_CTRL +0x1A4, MTIME +0x1B0, MTIMEH +0x1B4, MTIMECMP +0x1B8, MTIMECMPH +0x1BC.
- **Locks:** LR/SC and AMO, no EXTEXCLALL.
- **Image:** IMAGE_DEF with the RISC-V CPU field plus an ENTRY_POINT item; UF2 family `0xe48bff5a`.
- **Shared with the Arm version:** clocks, ticks, resets, linker map, core 1 start, FIFO.
- **Shared with other RISC-V work:** context switch and `System.BB.CPU_Primitives` for RV32, which the ESP32-C3 needs as well. So do it after the C3.
- **Test:** rp2350js has `coreArch: 'riscv'`; I did not run it.

## 13. Order of work

1. Whole-word register constants and clock units for both chips, with SPARK on the PLL and divider arithmetic and on the mask functions.
2. Support library from compiler-rt.
3. `light` for both chips, FIFO console, harness with the checks of 11.3.
4. `light-tasking`, one core. This completes step 1 of issue 41.
5. `Max_CPUs = 2` with the corrections of section 7.
6. `embedded`.
7. UF2 images for the boards.
8. PSPLIM, more interrupt levels, RAM placement. Hazard3 after the ESP32-C3.

SPARK is realistic for the FIFO, clock arithmetic, mask functions, time extension and configuration checks. The context switch, trap entry and register access stay outside and need a stated contract.

## 14. Decisions

- **D1** `Max_CPUs` defaults to 1; 2 is offered as "simulator-tested" until the boards have run the stress test.
- **D2** TIMER ALARM3, tickless, on both chips. SysTick stays free.
- **D3** RP2350 Secure only.
- **D4** At start, peripherals go into reset; the runtime releases only the timer, but enables all clocks except HSTX.
- **D5** A crystal is required.
- **D6** SVD record types are not used inside the runtime.
- **D7** Soft float from compiler-rt first, boot ROM float later.
- **D8** The maintainer reports defects upstream himself (section 2).

## 15. Open points

- No board run. Not modelled in the emulators: flash timing, boot2 speed settings, clock switching glitches, real exclusive monitors.
- `light` and `embedded` with GNAT-LLVM not built. No link without libgcc yet.
- The `Volatile_Full_Access` defect should be fixed in GNAT-LLVM; user drivers based on SVD records are affected.
- Points marked MEMORY need the datasheets.

## 16. How to repeat the measurements

```
export R=<work>/research/rp2 T=$R/work/llt
export PATH=<build>/tc/llvm/bin:<build>/tc/arm/bin:$PATH
export XU="g-io s-textio setup_clocks s-bootro s-parame s-secsta"
# RP2350, two cores: compile, link, run
bash $T/mk.sh 50 $T/rs50 --target=thumbv8m.main-none-eabihf -mcpu=cortex-m33
bash $T/lk.sh 50 $T/rs50 - $T/start50.S "-mthumb -mcpu=cortex-m33 -mfloat-abi=hard -mfpu=fpv5-sp-d16" --target=thumbv8m.main-none-eabihf -mcpu=cortex-m33
F=$(arm-eabi-nm $T/b50/app/main.elf | awk '/console_fifo/{print $1}')
cd $R/work/img && EXCL=1 node hang.cjs $R/work/emu/node_modules/rp2350js 2350 $T/b50/app/main.elf $F 800
# RP2040, one core, in rp2040js
N=$R/npm/inst/node_modules; node run40j.cjs $N/rp2040js $N/rp2350js $T/b41/app/main.elf 60
```

The scratchpad is temporary: copy `R/work/img`, `R/work/compiler-repro` and the patch before it is cleared.
