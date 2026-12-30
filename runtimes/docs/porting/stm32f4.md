# STM32F401, F405/F407, F411, F446: plan for the runtimes

Marks: **[M]** measured here (compiled, ran, read back). **[R]** read in the named source.
**[I]** inferred or from memory; check before relying on it. No board was used.

`P` = `<work>/research/stm32f4` (sources, emulators, prototype).
Working prototype: `P/proto` (section 9). Start from it.

## 1. Result in short

1. One light-tasking source tree compiled with GNAT-LLVM boots and runs for F401 at 84, F407 at 168,
   F411 at 96, F446 at 168 and F446 at 180 MHz (over-drive) in Renode, and for all five in QEMU
   8.2.2 and 9.2.4. The test has two floating-point tasks, a protected interrupt handler that uses the
   FPU, and `delay until`. No register was lost and 99 wake-ups took 990 993 us of virtual time. [M]
2. The FSF 16.1 images do **not** boot in QEMU 8.2.2 or 9.2.4: they hang in `_ada_setup_pll`. [M]
   With bounded waits and an "is there a clock unit" test, the same image boots everywhere. [M]
3. The stock `nucleo_f401re` runtime sets **168 MHz on an 84 MHz part**, with the regulator scale meant
   for 60 MHz. Do not adopt its clock code. [M]
4. **GNAT-LLVM ignores `Volatile_Full_Access` when it is an aspect of a record *object*.** The access is
   split into byte and halfword accesses. As an aspect of the *type* it works. [M] This affects every
   target and every driver, not only STM32 (section 6.1).
5. A runtime built with `-gnata` stops at three assertions: one because of item 4 (GNAT-LLVM only), one that is wrong
   in the source (fails with GCC too), one that shows a missing interrupt lock. Fixes are in section 6. [M]
6. The clock set-up is proved by GNATprove: 52 checks, termination included, for F407 and F446 at 180 MHz. [M]

## 2. Sources

| What | Where | Commit | Licence |
|---|---|---|---|
| bb-runtimes, `release/bb-runtimes-restructuring` | `<work>/up/bbr` | ba6bcc9788958ef358bb0caa734966e113ddebc8 | GPL-3+ with GCC RLE 3.1 |
| FSF 16.1 `light-tasking-{stm32f4,nucleo_f401re,feather_stm32f405}` | `<build>/tc/arm/arm-eabi/lib/gnat/` | GCC 16.1.0 | same |
| damaki/community-bb-runtimes, `stm32f4_src/` (F411/F446 support) | `P/cbr` | 6acbfc8d776d464b9362c625cf79b9c100a2e3c1 | same |
| ST CMSIS device F4 (registers, IRQ, limits) | `P/cmsis-device-f4` | 8c79dcf2f1d866d139a5d66240083ae6194b6dd1 | Apache-2.0 |
| ST HAL F4 (over-drive order) | `P/stm32f4xx-hal-driver` | fc6e7d820491b7bd42758024cdf07902caf4a9f8 | BSD-3-Clause |
| STM32CubeF4 (clock examples) | `P/STM32CubeF4` | fedbbfd96972b1d6d6a59dc96e3c23ebb4ae2c06 | per component |
| Zephyr (board HSE, memory sizes) | `P/zeph` | e9b9464cc798b76da369a4a03328531940284f2c | Apache-2.0 |
| platform-ststm32 (board to part number) | `P/pio` | fa8125f74c0ec68f856ec87338878e9f86f74e19 | Apache-2.0 |

- The FSF 16.1 `s-bbbosu`, `s-bbcppr`, `s-bcpcst`, `setup_pll`, `s-bbpara`, `s-bbmcpa`, `start-*.S` are
  identical to the bb-runtimes branch. [R] There is no newer STM32F4 fix to fetch there.
- damaki's tree has correct limit tables for F411 and F446 but **no F401**, no HSI fallback, no timeouts. [R]
  Use it as a cross-check, and take its `tests/testcases` as test ideas.
- Its `LLM_POLICY.md` refuses contributions made with an LLM: do not send our code there. [R]
- ST and Zephyr files are only fact sources. No text is copied, so they add no licence text.

## 3. Crates, configuration, files

One leaf crate per profile: `light_stm32f4`, `light_tasking_stm32f4`, `embedded_stm32f4`. All parts share
the Cortex-M4F code generation, so one crate serves all; the device is a configuration variable.

| Variable | Type | Default | Meaning |
|---|---|---|---|
| `Device` | Enum F401, F405, F407, F411, F446 | F407 | limits, vector table, interrupt names |
| `Flash_KB` | Integer | 512 | 128 to 1024, checked against `Device` |
| `SRAM_KB` | Enum/Integer | from table 4 | only F401 has two values |
| `HSE_Hz` | Integer | 0 | 0 = use HSI only |
| `HSE_Bypass` | Boolean | false | true on Nucleo (clock from ST-LINK) |
| `PLL_N`, `PLL_P`, `PLL_Q` | Integer | table 5 | |
| `AHB_Hz` | Integer | 168_000_000 | must equal the PLL result; else compile error |
| `Interrupt_Stack_Size` | Integer | 2048 | bytes |
| `Clock_Failure` | Enum Stop, Run_On_HSI | Stop | see 5.3 |
| `Console_FIFO` | Integer | 1024 | 0 legal; common to all runtimes |

The prototype does not yet implement `HSE_Hz = 0`, `Flash_KB`, `SRAM_KB` or `Clock_Failure`.

New files (names are the krunched ones that `-gnatg` accepts [M]):

| File | Content | Start from |
|---|---|---|
| `s-bbmcpa.ads` | limits per device | `P/proto/src/` |
| `s-bbbopa.ads` | clock plan, all static, `Compile_Time_Error` | `P/proto/src/` |
| `s-bbpara.ads` | parameters; no `System.STM32` | `P/proto/src/` |
| `s-stmclo.ads/.adb` | `System.STM32_Clocks.Setup`, SPARK | `P/proto/src/` |
| `s-closta.ads` | `System.Clock_Status.Current` | `P/proto/src/` |
| `start.S` | reset code, no libc symbols | `P/proto/start.S` |
| `stm32f4.ld` | layout, sizes through `--defsym` | `P/proto/f4.ld` |
| `<device>/handler.S`, `<device>/a-intnam.ads` | generated once from CMSIS, then committed | section 7 |

Unchanged from bb-runtimes: `s-bbbosu__armv7m`, `s-bcpcst__pendsv`, the common gnarl units.
Changed: `s-bbcppr__armv7m`, `s-bbprot` (section 6).
Dropped: `s-stm32*`, `i-stm32-*`, `setup_pll`, `s-bbmcpa.adb`, the UART `s-textio`, `start-common.S`
(it holds Cortex-M7 cache and TCM code), and all calls to `__libc_init_array`, `__libc_fini_array`, `exit`.

GNAT rules met on the way [M]: no `use` clause in the spec of a predefined unit (use `package Cfg renames` and
`use type`); a unit with `No_Elaboration_Code_All` may only `with` units that have it too (use
`pragma Restrictions (No_Elaboration_Code)`); with `-gnatg` the object must be named after the unit and warnings
are errors.

## 4. Memory

Sources: CMSIS headers and Zephyr `dts/arm/st/f4`. [R]

| Part | Flash 0x08000000 | SRAM 0x20000000 | CCM 0x10000000 | Backup SRAM 0x40024000 |
|---|---|---|---|---|
| F401xB / xC | 128 / 256 K | 64 K | none | none |
| F401xD / xE | 384 / 512 K | 96 K | none | none |
| F405xG, F407xE / xG | 1024 K, 512 / 1024 K | 128 K (112+16) | 64 K | 4 K |
| F411xC / xE | 256 / 512 K | 128 K | none | none |
| F446xC / xE | 256 / 512 K | 128 K (112+16) | none | 4 K |

- Stock bb-runtimes gives the F401 a 64 K CCM that does not exist. [R] Define the region only for F405/F407;
  elsewhere a `.ccmdata` input section must be a link error.
- CCM is on the D-bus only: no code and no DMA. [R] Use it for `.ccmdata`, `.ccmbss` and, by choice, stacks.
  Do not put task stacks there by default: a DMA buffer on a stack would fail without a message.
- Vector table: at most 16 + 97 = 113 words (F446), so 512-byte alignment for `VTOR`. Put the full table at
  0x08000000 for tasking. The prototype keeps two tables; that is not needed.
- Prototype size, test included, F407: about 13.3 K text, 5.1 K data, 13.2 K bss (4 K of it interrupt stack). [M]

## 5. Clocks

### 5.1 Limits per device [R: CMSIS headers and HAL]

| | F401 | F405/F407 | F411 | F446 |
|---|---|---|---|---|
| SYSCLK max | 84 MHz | 168 | 100 | 180; above 168 only with over-drive |
| APB1 / APB2 max | 42 / 84 | 42 / 84 | 50 / 100 | 45 / 90 |
| VCO output | 192 to 432 | 100 to 432 | 100 to 432 | 100 to 432 |
| `PWR_CR.VOS` | 1: <=60, 2: <=84 | bit 14: 0: <=144, 1: <=168 | 1: <=64, 2: <=84, 3: <=100 | 1: <=120, 2: <=144, 3: above |
| Flash wait states, 2.7 to 3.6 V | 30/60/84 | 30/60/90/120/150/168 | 30/64/90/100 | 30/60/90/120/150/180 |

The limits hold for 2.7 to 3.6 V. Below that the tables differ and are not supported; say so in the README.

### 5.2 Presets

The PLL input is always 1 MHz (`M` = HSE in MHz, or 16 for HSI). HSE and HSI then give the same nominal SYSCLK, so
`Clock_Frequency` stays right after a fallback, within the accuracy of HSI (about 1 %, [I]).

| Device | N | P | Q | SYSCLK | APB1, APB2 | WS | VOS | USB 48 MHz |
|---|---|---|---|---|---|---|---|---|
| F401 | 336 | 4 | 7 | 84 | /2, /1 | 2 | 2 | yes |
| F405/F407 | 336 | 2 | 7 | 168 | /4, /2 | 5 | 1 | yes |
| F411 default | 384 | 4 | 8 | 96 | /2, /1 | 3 | 3 | yes |
| F411 option | 400 | 4 | 9 | 100 | /2, /1 | 3 | 3 | no (44.4) |
| F446 default | 336 | 2 | 7 | 168 | /4, /2 | 5 | 3 | yes |
| F446 option | 360 | 2 | 8 | 180 | /4, /2 | 5 | 3 + over-drive | no (45) |

Boards [R: Zephyr, PlatformIO, CubeF4]:

| Board | Part | HSE |
|---|---|---|
| Black Pill F401 | F401CC or CE | 25 MHz crystal |
| Black Pill F411 | F411CE | 25 MHz crystal |
| F4 Discovery | F407VG | 8 MHz crystal |
| F411E Discovery | F411VE | 8 MHz crystal |
| Black F407VE | F407VE | 8 MHz crystal |
| Feather F405 | F405RG | 12 MHz crystal |
| Nucleo-64 F401RE, F411RE, F446RE | xE | 8 MHz **bypass** from ST-LINK |

### 5.3 Start-up sequence (as in the prototype [M])

1. `cpsid i`, MSP, `VTOR`, CPACR (0xE000ED88, bits 23:20), `CCR.STKALIGN`, `dsb`, `isb`. Copy `.data`, clear `.bss`.
2. Read `RCC_CR` (0x40023800). 0 means no clock unit: a chip that runs has an oscillator on. Status `No_Clock_Unit`, return.
3. HSI on, wait; SW = HSI, wait; PLL, HSE, CSS off, wait; clear HSEBYP; `CFGR := 0`; `CIR := 16#00FF_0000#`.
   This also handles entry from the DFU loader.
4. `RCC_APB1ENR` (0x40023840) bit 28, then a dummy read. Set `PWR_CR.VOS` (0x40007000, bits 15:14) while the PLL is off.
   If VOS is not 0 and `PWR_CR` reads 0, status `No_Clock_Unit`, return.
5. HSEBYP if configured, then HSEON. Wait at most 100 ms. On timeout switch HSE off and use HSI with M = 16.
6. One write to `RCC_PLLCFGR` (0x40023804). Keep value 2 in bits 30:28 (PLLR on F446, reset value elsewhere). PLLON,
   wait for PLLRDY 2 ms, then `PWR_CSR` (0x40007004) VOSRDY bit 14, 2 ms. VOSRDY rises only with the PLL on.
7. Over-drive, F446 above 168 MHz: ODEN (bit 16), wait ODRDY (16); ODSWEN (17), wait ODSWRDY (17). No other
   peripheral clock may be on (HAL `hal_pwr_ex.c`).
8. `FLASH_ACR` (0x40023C00): caches off, reset (bits 11, 12), then latency + ICEN + DCEN + PRFTEN. **Read the latency back** before
   the switch. On F405/F407 set PRFTEN only if `DBGMCU_IDCODE` (0xE0042000) REV_ID is not 0x1000 (CubeF4 example uses >= 0x1001).
9. Prescalers first, then `SW = PLL`, wait for SWS.

Every wait uses SysTick counting HSI, plus a loop bound that ends it if SysTick does not count.
`System.Clock_Status.Current` (symbol `__clock_status`): 0 not run, 1 PLL from HSE, 2 PLL from HSI, 3 no clock unit, 4 failed.

After status 4 the core runs at 16 MHz while `Clock_Frequency` says otherwise, so all times are wrong. Default `Stop`: call the last chance
handler. The prototype always continues; add the choice.

## 6. Upstream and compiler defects to fix

### 6.1 `Volatile_Full_Access` on a record object (GNAT-LLVM) [M]

Test: `P/vfa/v.adb`, disassembled at -O0 and -O2, compared with GCC.

| Declaration | GNAT-LLVM | GCC |
|---|---|---|
| `R : Rec with Volatile_Full_Access` (object) | `ldrh`, `ldrb`, `ldrb`, `strh`, `strb`, `strb` | one `ldr`, one `str` |
| `type Rec ... with Volatile_Full_Access` | one `ldr`, one `str` | same |
| `type Rec ... with Atomic` | one `ldr`, one `str` | same |
| component whose type has the aspect | one `ldr`, one `str` | same |
| object only `Volatile` | rewrites all fields, piece by piece | byte access |

- Rule for all runtimes and drivers: **put the aspect on the type**, or use a scalar `Unsigned_32` register. Search every adopted
  source for record registers with the aspect on the object, or with only `Volatile`.
- Better: fix the compiler. `Has_Full_Access` in `llvm-interface/gnatllvm-utils.adb:344` already looks at the entity, so the loss is
  probably where the whole object is loaded or stored [I]. This is a task for the compiler branch.

### 6.2 `AIRCR` in `s-bbcppr__armv7m.adb:216` [M]

The record is only `Volatile`. GNAT-LLVM writes VECTKEY and PRIGROUP separately, but the hardware needs both in one word.
In the emulators the priority group is not set. With 4 priority bits the reset grouping should behave the same [I], so nothing visible fails on
STM32F4, but the code is wrong for every ARMv7-M runtime (Teensy 4 too). Fix: `Volatile_Full_Access` on `AIRCR_Register`.

### 6.3 `Context_Switch` with interrupts enabled, `s-bbcppr:340` [M]

`Interrupt_Handler` in `s-bbbosu` restores PRIMASK before `Interrupt_Request_Handler` tests `Context_Switch_Needed`, so
`pragma Assert (PRIMASK = 1)` fails after some hundred interrupts. Fix: `Disable_Interrupts;` before the test; `Enable_Interrupts` follows
at the end. No wrong behaviour was seen without the fix.

### 6.4 Wrong assertion, `s-bbprot.adb:118` [M, GCC and GNAT-LLVM]

With PendSV the switch is pending there, so `Running_Thread` is still the old, blocked task. Assert `First_Thread.State = Runnable` instead.

With 6.2 to 6.4 the `-gnata` image runs in Renode and QEMU without a failure. [M] Add such a build to CI.

### 6.5 Stock STM32F4 defects that the new files remove

- F401: 168 MHz, VOS scale 3, 5 wait states, range checks from the F7. [M/R]
- F401 `a-intnam.ads` from the SVD misses WWDG, all DMA streams, TIM4/5, USART1/2/6. [R]
- No timeout anywhere, PLL only from HSE, no bypass: a Nucleo without the right solder bridge hangs. [R]
- LSI is switched on without need; that loop would hang even in QEMU 11.2. [R]
- No latency read-back, no delay after PWREN. [R]
- First vector table has five entries, so a BusFault or UsageFault jumps into code. [R]

## 7. Interrupts

Generate `a-intnam.ads` and `handler.S` per device from
`awk '/^typedef enum/{f=1} f; /IRQn_Type;/{exit}' Include/<dev>.h | grep -E 'IRQn +='`; commit the result with the CMSIS commit id.

`Number_Of_Interrupts` is the **highest IRQ number** (range `-1 .. N`): F401 84, F405/F407 81, F411 85, F446 96. Vector words: 16 + N + 1.

All parts: WWDG 0, PVD 1, TAMP_STAMP 2, RTC_WKUP 3, FLASH 4, RCC 5, EXTI0..4 6..10, DMA1_Stream0..6 11..17, ADC 18, EXTI9_5 23, TIM1_BRK_TIM9 24,
TIM1_UP_TIM10 25, TIM1_TRG_COM_TIM11 26, TIM1_CC 27, TIM2..4 28..30, I2C1_EV/ER 31/32, I2C2_EV/ER 33/34, SPI1/2 35/36, USART1/2 37/38, EXTI15_10 40,
RTC_Alarm 41, OTG_FS_WKUP 42, DMA1_Stream7 47, SDIO 49, TIM5 50, SPI3 51, DMA2_Stream0..4 56..60, OTG_FS 67, DMA2_Stream5..7 68..70, USART6 71,
I2C3_EV/ER 72/73, FPU 81.

| Extra | F401 | F411 | F405/F407 | F446 |
|---|---|---|---|---|
| CAN1 TX, RX0, RX1, SCE 19..22; CAN2 63..66 | - | - | yes | yes |
| USART3 39; TIM8_BRK_TIM12, UP_TIM13, TRG_COM_TIM14, CC 43..46 | - | - | yes | yes |
| 48 | - | - | FSMC | FMC |
| UART4/5 52/53, TIM6_DAC 54, TIM7 55 | - | - | yes | yes |
| ETH 61, ETH_WKUP 62 | - | - | F407 only | - |
| OTG_HS_EP1_OUT, EP1_IN, WKUP, HS 74..77 | - | - | yes | yes |
| DCMI 78 | - | - | F407 only | yes |
| RNG 80 | - | - | yes | - |
| SPI4 84 | yes | yes | - | yes |
| SPI5 85 | - | yes | - | - |
| SAI1 87, SAI2 91, QUADSPI 92, CEC 93, SPDIF_RX 94, FMPI2C1_EV/ER 95/96 | - | - | - | yes |

## 8. Timekeeping and FPU

- **Alarm: keep SysTick** (1 kHz, periodic, as in `s-bbbosu__armv7m`). It works on all four and takes no timer from the user. TIM2/TIM5 (32 bit, IRQ
  28/50) would allow a tickless idle, but cost an application timer and need a clock enable that no emulator checks.
- `delay until` in the user's low-power modes stops SysTick; document it.
- PendSV: the "naked" handler comes out right with GNAT-LLVM: no prologue, saves s16 to s31 only when EXC_RETURN bit 4 is 0. [M]
- Lazy stacking stays at the reset default (ASPEN and LSPEN). Interrupts that overwrite FP registers lost nothing in either task;
  `P/proto/test/fpregs.S` checks s16 to s31 one by one. [M] Emulators do not prove the lazy-stacking hardware itself.
- Cortex-M4 r0p1 errata 776924 (VDIV/VSQRT and short handlers) and 838869 (store before exception return): from memory [I], no source reachable.
  A `dsb` before the return of the IRQ trap would cover the second. Check the Arm errata notice first.

## 9. Prototype and how to run it

```
cd P/proto
XU=irq bash build.sh f407                         # f401 f411 f446 f446od; about 10 s with one job
bash rrun.sh f407                                 # Renode, 1 s of virtual time, prints counters and registers
bash qrun.sh qemu-system-arm out/f407/t.elf 3 netduinoplus2
TAGX=_a GX=-gnata AX=-gnata XU=irq bash build.sh f407   # assertions on
gnatprove -P prv/p.gpr -j1 --level=1              # copies of the units under non-System names
```

`up/` holds the FSF 16.1 units with the changes of section 6 (originals in `dbg/`). `common/` holds the memory functions
of the `exceptions` research folder, `builtins.a` comes from there too.

Switches: `llvm-gcc --target=thumbv7em-none-eabihf -mcpu=cortex-m4 -c -O2 -ffunction-sections -fdata-sections -gnatg -gnatp -gnatn2 -nostdinc -I...`;
`clang` with the same target for `.S`; `ld.lld --gc-sections -T f4.ld --defsym=__sram_size=... --defsym=__flash_size=...`.
`libgnarl.a` must come before `libgnat.a`: both define `__gnat_get_secondary_stack`. [M]

Renode results, 1 s virtual [M] (all: status 1, 99 wake-ups, 990 993 us, 1852 interrupts, 0 errors):

| Image | PLLCFGR | CFGR | PWR_CR / CSR | ACR latency |
|---|---|---|---|---|
| F401 84 MHz | 0x27415408 | 0x100A | 0xC8C00 / 0x4000 | 2 |
| F407 168 | 0x27405408 | 0x940A | 0xCCC00 / 0x4000 | 5 |
| F411 96 | 0x28416019 | 0x100A | 0xCCC00 / 0x4000 | 3 |
| F446 168 | 0x27405408 | 0x940A | 0xCCC00 / 0x4000 | 5 |
| F446 180 | 0x28405A08 | 0x940A | 0xFCC00 / 0x34000 | 5 |

Fault cases on F411 with a scripted RCC: HSE dead gives status 2 and PLLCFGR 0x28016010 (HSI, M = 16); PLL dead gives status 4 and HSI. Both run on. [M]
F407 image without PWR and FLASH units, as in QEMU 11.2: status 3, runs. [M]
Setting F401 to 168 MHz stops the compiler: "SYSCLK above the limit of this device". [M]

## 10. What each test route can show

| | QEMU 8.2 / 9.2 | QEMU >= 11.2 | Renode 1.17.1 | Board |
|---|---|---|---|---|
| Models | `netduinoplus2`, `olimex-stm32-h405`: both F405 | same | any, with our own `.repl` | |
| RCC | absent (8.2) or plain storage (9.2): ready bits never set [M] | ready bits and SWS mirrored (commit 231640e691) [R] | mirrored [M] | real |
| PWR, FLASH | absent | absent [R] | present, incl. over-drive [M] | real |
| SysTick rate | fixed 168 MHz: F401 runs twice as fast | same | set per device | real |
| Highest IRQ | 95: F446 IRQ 96 not testable [R] | same | 96 possible | real |
| CCM | 64 K | same | in our `.repl` | real |
| Shows scheduler, FPU switch, NVIC | yes [M] | yes | yes [M] | yes |
| Shows clock limits, missing clock enable, wait states, crystal | no | no | no | yes |

The stock Renode `stm32f4.repl` has no CCM, 256 K SRAM and a 72 MHz SysTick, and loads an SVD from the network. Ship our own files (`P/proto/test/*.repl`).

**Gate for CI:** Renode per device (counters, registers, status), the HSE-dead and PLL-dead cases, QEMU `netduinoplus2` for F407, one `-gnata` build,
GNATprove on the clock unit for each preset, and the compile-error cases.

**Images for the board tests** (the user runs them):
1. MCO1 on PA8 (HSE or HSI) and MCO2 on PC9 (SYSCLK / 5), measured with a scope or logic analyser. PC9 is missing on the 48-pin Black Pill; use PA8 with the PLL there.
2. LED toggled by `delay until` at 1 Hz, compared with a clock over 10 minutes.
3. Black Pill configured with the wrong `HSE_Bypass`, to force the fallback; read `__clock_status` with the debugger.
4. The two-task FPU and interrupt test for one hour, counters read over SWD.
5. Start after DFU upload without a reset.
Until these ran, label the runtimes "simulator-tested", not production-ready.

## 11. Order of work

1. Fix 6.1 in the compiler or apply the type rule; fixes 6.2 to 6.4 in the shared ARMv7-M sources (also used by Teensy).
2. Bring the five prototype units into the source tree; add `HSE_Hz = 0`, memory variables, `Clock_Failure`.
3. Generate tables and names per device; linker script with the full vector table at the start and CCM for F405/F407.
4. `light` first (same start code, no gnarl), then `light-tasking`, then `embedded` (needs the exception work of the `exceptions` plan).
   Only light-tasking was built here.
5. Console FIFO, crates, CI, board images.
