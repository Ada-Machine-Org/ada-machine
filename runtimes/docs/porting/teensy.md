# Plan: Teensy 3.x, Teensy 4.x, and short plans for nRF52, SAMD51, SAMD21

For the engineer who writes the runtimes under `runtimes/` on branch `rts` of ada-machine.
Written 2026-12-29.

Marks used below:

- **[M]** measured: compiled or run in this session.
- **[R]** read in the named source.
- **[I]** inferred, or from memory of a manual that was not reachable. Check it before relying on it.

`R/` stands for `<work>/research/teensy/`. That folder can be cleared, so copy what you
want to keep.

## 1. Result in short

1. No Ada runtime for any Teensy, Kinetis, i.MX RT or SAMD chip exists in bb-runtimes `ba6bcc9` [R] or among the
   runtime crates of the Alire index `6a30624` [R]. The kernel can be reused. New work per chip is start-up, clock, alarm,
   vector table and linker script.
2. The design works with GNAT-LLVM in simulation [M]. The bb-runtimes GNARL (light-tasking), compiled by
   `<build>/tc/llvm`, runs with a **tickless** alarm on
   - Cortex-M7 (Teensy 4.1 image layout, GPT1 at 24 MHz) in Renode 1.17.1, and
   - Cortex-M4F (Teensy 3.6 layout, PIT0/PIT1 at 60 MHz) in Renode with PIT and WDOG models written for this test.
   Section 3 has the numbers and what they do not show.
3. Order of work:

| Rank | Target | Effort | Test route without a board |
|---|---|---|---|
| 1 | nRF52840, nRF52833 | Low: runtimes exist, adapt them | Renode has nRF52840 with RTC0..2. nRF52833 needs an own `.repl` |
| 2 | Teensy 4.0, 4.1 | Medium: kernel part prototyped, clock and MPU open | Renode `imxrt1064.repl` plus a small overlay |
| 3 | Teensy 3.6, 3.5 | Medium: kernel part prototyped, clock open | Renode `nxp-k6xf.repl` plus own PIT, WDOG and strict MCG models |
| 4 | Teensy 3.2 | Small after rank 3, but no FPU and other IRQ numbers | Own Renode `.repl` with the same models |
| 5 | SAMD51 (Feather M4) | Medium to high: everything new | Renode `atsamd51g19a.repl`; no timer model found there |
| 6 | SAMD21 (Zero, Feather M0) | Medium to high: also ARMv6-M, 32 KB RAM | Renode `atsamd21j17d-aft.repl` with TC4 and RTC models |

The user asked for the Teensys "if possible" and named the others only as "other common Maker targets". If time is short,
do ranks 1 to 3.

## 2. Sources

| What | Where | Commit | Licence and use |
|---|---|---|---|
| bb-runtimes | `<work>/up/bbr` | `ba6bcc9` | GPL-3 with GCC RLE 3.1. Code may be adapted |
| community-bb-runtimes nRF52 16.1.0 | `R/damaki/`, from github.com/damaki/community-bb-runtimes release v16.1.0 | release | GPL-3 with GCC exception. Code may be adapted |
| Teensy core | `R/cores` | `27adf000` | MIT text **plus** clause 2 (PJRC devices must be included in lists of target devices). Extra restriction: **facts only** |
| teensy_loader_cli | `R/teensy_loader_cli` | `03fca415` | GPL-3. Host tool, called as a program only |
| NXP headers and drivers | `R/hal_nxp` (`git show`) | `988839a3` | BSD-3-Clause in the device headers looked at |
| Zephyr | `R/zephyr` | `e9b9464c` | Apache-2.0. Facts only, to keep one licence in the runtime |
| CMSIS-SVD data | `R/cmsis-svd-data`, copies in `R/svd` | `c65f8551` | Atmel: BSD or Apache-2.0. Freescale: a PDF licence agreement, **not read**. Read it before committing files generated from those SVDs |
| Arduino SAMD core (Adafruit) | `R/boot/adafruit_ArduinoCore-samd` | `7906ef3b` | LGPL-2.1. **Facts only** |
| Adafruit nRF52 bootloader | `R/boot/adafruit_Adafruit_nRF52_Bootloader` | `c5c0ae3f` | Licence not read. Offsets only |
| Atmel headers | `R/hal_atmel` | `3a32570e` | ASF licence. Facts only |
| Renode | `R/rn` (1.17.1 portable) | infrastructure read at `c822309f` | MIT |

Write register packages by hand, only for the registers used, with the address and the name of the source in a comment.
This avoids the open Freescale question and keeps the packages small enough for SPARK.

## 3. What was measured

Prototype: `R/p4` (Teensy 4.1) and `R/p4/k66` (Teensy 3.6). Built from the unmodified light-tasking sources of the FSF
stm32f769disco runtime, with only `s-bbbosu.adb`, `s-bbpara.ads` and `a-intnam.ads` replaced and a new start file and
linker script. Test program: a 1 kHz `delay until` task, a task waiting on a protected entry released by a 1 kHz user
interrupt, and a main program that checks a floating-point result while it is preempted.

| | Teensy 4.1 layout | Teensy 3.6 layout |
|---|---|---|
| Switches | `--target=thumbv7em-none-eabihf -mcpu=cortex-m7` | same with `-mcpu=cortex-m4` |
| Deadlines met of 1000 | 1000, none early | 1000, none early |
| Largest lateness (virtual time) | 17 us | 8 us |
| User interrupts in 2.5 s | 2499 (GPT2, IRQ 101) | 2499 (PIT2, IRQ 50) |
| Wrong floating-point results | 0 (double) | 0 (single) |
| Code (`.vectors` and `.text`) | 13.6 KB | 12.6 KB without the vector page |

**These runs do not show** that a board boots. Renode does not run the boot ROM, ignores FlexRAM, CCM and IOMUXC_GPR
writes, has no cache or MPU timing, and reports no missing clock. PLL set-up was left out of both prototypes. The PIT and
watchdog models were written by the same person as the code they check. The idle path (WFI) was not exercised, because the
main program never blocks. `embedded` and `light` were not built.
For the Teensy 3.2 case (`thumbv7em-none-eabi -mcpu=cortex-m4`, `Has_FPU := False`) all runtime units compile [M], but no image was
linked or run: the soft-float helpers are missing. Nothing was compiled for nRF52, SAMD51 or SAMD21.
The MSP/PSP switch, the GPT and the PIT code are therefore proven only as far as the models go.

### Findings for the common Cortex-M work

1. Missing helpers at link time [M], since the compiler ships no libgcc:
   - all cores: `__aeabi_memcpy`, `__aeabi_memcpy4`, `__aeabi_memclr4`, `__aeabi_ldivmod`. Provide also the `8` forms,
     `memset`, `memmove` and `__aeabi_uldivmod`;
   - M4F and M4 without FPU, as soon as `Long_Float` is used: `__aeabi_dadd`, `__aeabi_dmul`, `__aeabi_dcmplt`,
     `__aeabi_dcmpgt`, `__aeabi_d2uiz` in this program, so provide the full double set;
   - M4 without FPU: also the full single set `__aeabi_f*` [I]; the test program did not use `Float` there.
2. `System.Secondary_Stack.Single_Task` and `System.Tasking` both define `__gnat_get_secondary_stack`. One archive gives a
   duplicate symbol; `libgnarl.a` **before** `libgnat.a` links correctly [M].
3. `s-memory` needs `__stack_start` as well as `__stack_end` from the linker script [M].
4. In the vector table write `.word _start_rom`, not `_start_rom+1`. After `.thumb_func` the symbol already has bit 0 set;
   the extra 1 gave a usage fault with INVSTATE [M].
5. The nRF52 start files load `__data_words` and `__bss_words` with a 16-bit `movw` only [R]. 256 KB of .bss or more is
   cleared wrongly. Use start and end addresses with 32-bit loads, as in 5.3.
6. `s-bbcppr.adb` contains `Sys_Tick_Handler`, which imports `__gnat_alarm_time`. A tickless board unit must still export
   that symbol, or the SysTick handler must become a separate unit (better).
7. The upstream `s-bbbosu__armv7m.adb` interrupts every 1 ms and has 1 ms alarm granularity [R]. Do not use it here.

## 4. Files

Shared by all targets here (coordinate names with the RP2040 and STM32 work, which needs the same units):

```
runtimes/arm/cortex-m/
  s-bbcppr.adb/.ads  s-bcpcst.adb        from bb-runtimes, PendSV switch
  s-bbbosu.ads                           from bb-runtimes
  s-bbbosu.adb                           NVIC part common; clock and alarm in a separate unit:
  s-bbalar.ads                           spec: Initialize, Read, Set, Clear, IRQ number
  arm-helpers.S / .adb                   __aeabi_* (or the shared helper library)
  system-*.ads                           one per priority width (2, 3 or 4 bits) and profile
runtimes/arm/kinetis/
  s-bbalar__pit.adb  start-kinetis.S  setup_clock.adb  kinetis_registers.ads
  mk20dx256/ mk64fx512/ mk66fx1m0/       handler.S, a-intnam.ads, s-bbpara.ads, s-bbmcpa.ads, memory-map.ld
runtimes/arm/imxrt1062/
  s-bbalar__gpt.adb  start-imxrt.S  setup_clock.adb  setup_mpu.adb  imxrt_registers.ads
  handler.S  a-intnam.ads  s-bbpara.ads  common.ld
  teensy40/ teensy41/                    boot_header.S, memory-map.ld
```

`a-intnam.ads` and `handler.S` can be generated from the SVD IRQ list (`python3 -I R/tools/svd.py R/svd/X.svd`), subject to
the licence note in section 2.

The console is `System.Text_IO` over `Console_FIFO` (D15). No file here may touch a UART, LPUART or USB register.

Configuration (Alire config package, with `pragma Compile_Time_Error` for a value that has no implementation, issue 39):
`Alarm_Timer`, `CPU_Frequency`, `Interrupt_Stack_Size`, for RT1062 also `ITCM_Banks`.

## 5. Teensy 4.0 and 4.1 (i.MX RT1062)

Core: Cortex-M7, FPU `fpv5-d16`, MPU, caches, 4 NVIC priority bits, 158 IRQs (0..157) [R: SVD, NXP header].
Switches: `--target=thumbv7em-none-eabihf -mcpu=cortex-m7 -ffunction-sections -fdata-sections`.
`System`: interrupt priorities 241..255 as in the STM32 runtimes. `Trap_Vectors = 17`, IRQ = IPSR - 16; the 8-bit mask is
enough (highest exception 173).

### 5.1 Flash image

| Address | Content |
|---|---|
| 0x6000_0000 | FlexSPI configuration block, 512 bytes |
| 0x6000_1000 | IVT (32 bytes), then boot data |
| 0x6000_2000 | vector table, 174 words = 0x2B8 bytes, aligned to 1024 |
| after it | code, constants, load image of `.data` |

Configuration block, all other words 0 [R: `cores/teensy4/bootdata.c`, offsets confirmed in Zephyr
`soc/nxp/imxrt/flexspi_nor_config.h`]:

| Offset | Value | Meaning |
|---|---|---|
| 0x000 | 0x42464346 | tag |
| 0x004 | 0x56010000 | version (Zephyr uses 0x56010400) |
| 0x00C | 0x00020101 | read sample from DQS pad loopback, CS hold 1, CS set-up 2 |
| 0x044 | 0x01060401 | NOR, 4 pads, clock code 6 = **100 MHz**, custom LUT |
| 0x050 | 0x0020_0000 / 0x0080_0000 | flash size, Teensy 4.0 / 4.1 |
| 0x080 | 0x0A1804EB, 0x32041EFF, 0x00002601 | read command 0xEB, 24-bit address on 4 pads, mode 0xFF, 4 dummy cycles, read |
| 0x1C0 | 256, 4096, 1 | page size, sector size, IP command clock |
| 0x1D0 | 0x0001_0000 | block size |

IVT: `0x432000D1, vector table, 0, 0 (no DCD), boot data, IVT, 0, 0`. The NXP header uses version 0x41 (`0x412000D1`),
PJRC 0x43. PJRC passes the address of its reset code as entry; NXP and Zephyr pass the **vector table**. Use the vector
table. Boot data: `0x60000000, image length, 0`. Take the length from the linker (`__image_size`).
PJRC fills the CSF pointer because of its recovery loader; NXP and Zephyr leave it 0. Whether the Teensy loader accepts 0
is a **board test**.

### 5.2 Memory

| Region | Address | Size |
|---|---|---|
| ITCM | 0x0000_0000 | `ITCM_Banks` * 32K |
| DTCM | 0x2000_0000 | (16 - `ITCM_Banks`) * 32K |
| OCRAM2 | 0x2020_0000 | 512K |
| Flash, usable | 0x6000_0000 | Teensy 4.0: 1984K. Teensy 4.1: 7936K (the rest holds PJRC's recovery image) |
| PSRAM (4.1, optional chips) | 0x7000_0000 | not used by the runtime |

Default: 2 banks ITCM (64K), 448K DTCM. Put `.data`, `.bss`, task stacks and the interrupt stack in DTCM, which is not
cached. Run code from flash through the instruction cache; offer `.itcm` for time-critical code. Offer `.dma` in OCRAM2.
Linker assertions (prototyped in `R/p4/t4.ld` [M]): block at 0x6000_0000 with size 0x200, IVT at 0x6000_1000, vector table
aligned to 1024, image length within the usable size.

### 5.3 Start-up sequence

Nothing may use the stack before step 3, because FlexRAM is being divided anew.

1. `cpsid i`. Disable SysTick (`0xE000E010 := 0`), which the ROM can leave running [R: PJRC].
2. FlexRAM [R: NXP `PERI_IOMUXC_GPR.h`, PJRC `startup.c`]:
   - GPR17 `0x400AC044` := `0xAAAAAAAA or (2**(2*ITCM_Banks) - 1)`; 2 banks give `0xAAAAAAAF` (10 = DTCM, 11 = ITCM);
   - GPR16 `0x400AC040` := `0x00200007` (ITCM on, DTCM on, use GPR17);
   - GPR14 `0x400AC038` := `0x00AA0000` (window size code 0xA = 512K for both).
3. `dsb; isb`. Set MSP to `__stack_end`.
4. Watchdogs [R: NXP `SystemInit`]:
   - WDOG1 `0x400B8000`, WDOG2 `0x400D0000`, 16-bit: clear WDE (bit 2) in WCR (+0), clear PDE (bit 0) in WMCR (+8);
   - RTWDOG `0x400BC000`: CNT (+4) := `0xD928C520` when CS.CMD32EN (bit 13) is set, else `0xC520` then `0xD928`;
     TOVAL (+8) := `0xFFFF`; CS (+0) := CS with EN (bit 7) cleared and UPDATE (bit 5) set.
5. **CLPCR `0x400FC054`: LPM (bits 0..1) := 0.** The reset value is 1 (WAIT). With it, WFI stops the core clock and
   SysTick. Zephyr clears it through `CLOCK_SetMode`. Do this before the idle task can run.
6. FPU: CPACR `0xE000ED88` or `0x00F00000`; `dsb; isb`.
7. Copy `.data` and `.itcm`, clear `.bss`, with 32-bit addresses. Tested form [M]:

```
	ldr r0,=__data_start
	ldr r1,=__data_end
	ldr r2,=__data_load
0:	cmp r0,r1
	ittt lo
	ldrlo r3,[r2],#4
	strlo r3,[r0],#4
	blo 0b
```

8. MPU and caches (5.5), clock (5.4), then `main`.

### 5.4 Clock, 600 MHz

CCM `0x400FC000`, CCM_ANALOG `0x400D8000`, DCDC `0x40080000` [R: SVD, PJRC `clockspeed.c`].

1. DCDC REG3 (+0xC) TRG (bits 0..4) := 18 (1.25 V; 800 mV + 25 mV * TRG). Wait for REG0 (+0) bit 31. Raise the voltage
   before raising the clock, and lower it after lowering the clock.
2. Select a safe clock: CBCMR (+0x18) PERIPH_CLK2_SEL to the 24 MHz crystal, CBCDR (+0x14) PERIPH_CLK_SEL := 1, wait for
   CDHIPR (+0x48) = 0.
3. PLL_ARM (+0 in CCM_ANALOG): DIV_SELECT := 100, ENABLE (bit 13), no POWERDOWN (12), no BYPASS (16). Wait for LOCK (31).
   Output 24 * 100 / 2 = 1200 MHz.
4. CACRR (+0x10) ARM_PODF := 1 (/2). CBCDR: AHB_PODF := 0, IPG_PODF := 3 (150 MHz). Wait for CDHIPR = 0.
5. CBCMR PRE_PERIPH_CLK_SEL := 3, CBCDR PERIPH_CLK_SEL := 0, wait for CDHIPR = 0.
6. CSCMR1 (+0x1C) PERCLK_CLK_SEL (bit 6) := 1, PODF := 0: GPT and PIT get 24 MHz from the crystal.

Every wait needs a limit and a defined failure (stay on the safe clock and record it), so that a bad crystal does not hang
the chip silently. First release: 528 MHz or 600 MHz without overclocking. Teensy speeds above 600 MHz are out of scope.

### 5.5 MPU and caches

Invalidate both caches, program the MPU, then enable the caches. Regions, after PJRC's list [R, facts]:
background no access (stops speculative reads of unmapped external memory); ITCM read-only and executable; first 32 bytes
no access (null pointers); DTCM no-execute; a 32-byte guard at the end of the environment stack; OCRAM2 write-back;
flash 16M read-only, cached; peripherals device memory, no-execute.
DMA buffers must be in DTCM or an uncached region. Document that for HAL authors.
Test first with caches off and compare the results.

### 5.6 Alarm: GPT

GPT1 `0x401EC000` IRQ 100, GPT2 `0x401F0000` IRQ 101 [R: SVD]. Make the timer selectable.
**Default GPT1**, because it is the one Renode models, so CI tests what users get. GPT2 stays free for the HAL.

| Register | Offset | Bits |
|---|---|---|
| CR | 0x00 | EN 0, ENMOD 1, DBGEN 2, WAITEN 3, CLKSRC 6..8 (5 = crystal), FRR 9, EN_24M 10, SWR 15 |
| PR | 0x04 | PRESCALER 0..11, PRESCALER24M 12..15 |
| SR | 0x08 | OF1..3 bits 0..2, write 1 to clear |
| IR | 0x0C | OF1IE bit 0 |
| OCR1 | 0x10 | compare |
| CNT | 0x24 | counter |

Init: CR := 0; IR := 0; SR := 0x3F; PR := 0; CR := 0x74A; then CR := 0x74B. NXP's driver writes CLKSRC in a second step
after a software reset; follow that order. `Ticks_Per_Second = 24_000_000`, wrap after 178.9 s,
`Max_Timer_Interval = 2**32 - 1`. The rate does not depend on the CPU clock.

Core of the prototype [M]:

```ada
function Read_Clock return BB.Time.Time is (BB.Time.Time (Timer_Interval (GPT.CNT)));

procedure Set_Alarm (Ticks : Timer_Interval) is
   Start : constant Timer_Interval := Timer_Interval (GPT.CNT);
begin
   GPT.OCR1 := Word (Start + Ticks);
   if Timer_Interval (GPT.CNT) - Start >= Ticks then      --  already passed
      NVIC_ISPR (Alarm_IRQ / 32) := 2 ** (Alarm_IRQ mod 32);
   end if;
end Set_Alarm;
```

The comparison uses modular subtraction, so it is right across the wrap. Prove that in SPARK on a pure function.
`Clear` writes SR := 1, then `dsb`: on the M7 the write can otherwise still be on its way when the handler returns, and
the interrupt is taken twice [I; the prototype has no `dsb`].

Do not use SysTick with its external clock: PJRC reports 100 kHz, not 24 MHz [R].

### 5.7 Loading

`teensy_loader_cli --mcu=TEENSY40 -w -v image.hex` (or `TEENSY41`). Intel HEX with addresses from 0x6000_0000. The user presses
the button, because the runtime has no USB code. The compiler folder has no `llvm-objcopy`; the tool chain needs it or an own
ELF-to-HEX step.

## 6. Teensy 3.2, 3.5 and 3.6 (Kinetis)

| | 3.1/3.2 MK20DX256 | 3.5 MK64FX512 | 3.6 MK66FX1M0 |
|---|---|---|---|
| Core and triple | M4, no FPU: `thumbv7em-none-eabi` | M4F: `thumbv7em-none-eabihf` | M4F: same |
| Flash | 256K at 0 | 512K at 0 | 1024K at 0 |
| RAM | 64K at 0x1FFF_8000 | 256K at 0x1FFF_0000 | 256K at 0x1FFF_0000 |
| Highest IRQ (SVD) | 91 (software IRQ 94 in PJRC's list) | 85 | 99 |
| PIT0..3 IRQ | **68..71** | 48..51 | 48..51 |
| Core clock / bus / flash, first release | 72 / 36 / 24 MHz | 120 / 60 / 24 MHz | 120 / 60 / 24 MHz |

4 NVIC priority bits on all three [R: SVD]. `Has_FPU := False` on MK20: the context switch then leaves out the FP registers.
RAM is two blocks that meet at 0x2000_0000. An unaligned or burst access across that address faults [I]. Keep the last 8 bytes
of the RAM region free (PJRC uses 262136 of 262144 bytes [R]) and do not place the stack across the boundary.

### 6.1 Flash configuration field, 0x400..0x40F

`FF * 12, DE, F9, FF, FF`. FSEC (0x40C) = 0xDE and FOPT (0x40D) = 0xF9 are PJRC's values [R]; Zephyr uses 0xFE and 0xFF.
**A wrong FSEC byte can secure the chip.** It must never be left to a fill value. Put it in its own section and assert:

```
.vectors 0       : { KEEP(*(.vectors)) }      > flash
.flashconfig 0x400 : { KEEP(*(.flashconfig)) } > flash
.text 0x410      : { *(.text .text.*) }       > flash
ASSERT(ADDR(.flashconfig) == 0x400 && SIZEOF(.flashconfig) == 16, "flash configuration field")
```

This links as intended: the word at 0x40C reads 0xFFFFF9DE in the image [M]. Add a check of these 16 bytes to the script that
makes the HEX file, so an image with another value is never handed to the user.
The vector table needs at most 116 words (0x1D0), so it fits below 0x400.

### 6.2 Start-up sequence

1. `cpsid i`. **First, the watchdog** `0x40052000`, 16-bit accesses only:
   UNLOCK (+0xE) := `0xC520`, UNLOCK := `0xD928`, two `nop`, STCTRLH (+0) := `0x0010` (off, ALLOWUPDATE kept).
   The unlock must come soon after reset and the keys close together (256 and 20 bus cycles [I]). So no copy loop and no Ada code
   before it, and no interrupt between the keys.
2. If PMC_REGSC `0x4007D002` bit 3 (ACKISO) is set, write it to release the pins after a deep sleep.
3. FPU on (K64, K66): CPACR or `0x00F00000`; `dsb; isb`.
4. K64, K66: system MPU CESR `0x4000D000`: clear bit 0. Its reset state blocks DMA, USB and Ethernet [R: Zephyr does the same].
   One documented write in the runtime is better than a hidden trap for every HAL.
5. Copy `.data`, clear `.bss`.
6. Clock (6.3), then `main`. K66 only: LMEM_PCCCR := `0x85000003` for the code cache [R: PJRC], after the first board run without it.

Leave the RTC and its oscillator alone.

### 6.3 Clock: 16 MHz crystal, FEI to FBE to PBE to PEE

OSC_CR `0x40065000` (8-bit): crystal load capacitors and ERCLKEN, as PJRC. MCG `0x40064000`, 8-bit: C1..C6 at +0..+5, S at +6.

1. C2 := RANGE 2, EREFS. C1 := CLKS 2, FRDIV 4.
2. Wait for S: OSCINIT0 (bit 1) = 1, IREFST (bit 4) = 0, CLKST (bits 2..3) = 2.
3. C5 := PRDIV. C6 := PLLS, VDIV. Wait for PLLST (bit 5) = 1 and LOCK0 (bit 6) = 1.
4. SIM_CLKDIV1 `0x40048044` **before** the switch, so that bus and flash are never too fast.
5. C1 := CLKS 0, FRDIV 4. Wait for CLKST = 3.

| | PRDIV | VDIV | PLL | OUTDIV1 / 2 / 4 (register values) |
|---|---|---|---|---|
| K20, 72 MHz | 5 (/6) | 3 (x27) | 72 MHz | 0 / 1 / 2 |
| K64, 120 MHz | 3 (/4) | 6 (x30) | 120 MHz | 0 / 1 / 4 |
| K66, 120 MHz | 1 (/2) | 14 (x30, output is half) | 120 MHz | 0 / 1 / 4 |

96 MHz on the K20 is an overclock by PJRC. 180 MHz on the K66 needs HSRUN: SMC_PMPROT `0x4007E000` bit 7 (write-once register),
PMCTRL `0x4007E001` RUNM := 3, wait for PMSTAT `0x4007E003` = 0x80 [R: `fsl_smc.h`], then PRDIV 1, VDIV 29, OUTDIV2 2, OUTDIV4 6.
Flash cannot be programmed in HSRUN [I]. Offer 180 MHz only after a board run.
Bound every wait as in 5.4.

### 6.4 Alarm: PIT0 as clock, PIT1 as one-shot

PIT `0x40037000`, clocked by the bus clock. SIM_SCGC6 `0x4004803C` bit 23 **first**: on a real chip an access to an unclocked
peripheral faults, and no simulator shows it.

| Register | Address | Bits |
|---|---|---|
| MCR | 0x4003_7000 | FRZ 0, MDIS 1 |
| LDVAL n | 0x4003_7100 + 16n | start value |
| CVAL n | 0x4003_7104 + 16n | current value, counts down |
| TCTRL n | 0x4003_7108 + 16n | TEN 0, TIE 1 |
| TFLG n | 0x4003_710C + 16n | write 1 to clear |

```ada
--  Initialize: SCGC6 or 2**23; MCR := 1; PIT (0).LDVAL := Word'Last; PIT (0).TCTRL := 1
function Read_Clock return BB.Time.Time is (BB.Time.Time (not Timer_Interval (PIT (0).CVAL)));

procedure Set_Alarm (Ticks : Timer_Interval) is      --  prototype [M]
begin
   PIT (1).TCTRL := 0;
   PIT (1).TFLG  := 1;
   PIT (1).LDVAL := Word (Timer_Interval'Max (Ticks, 1));
   PIT (1).TCTRL := 3;
end Set_Alarm;
--  Clear: TCTRL := 0; TFLG := 1
```

- `Ticks_Per_Second` is the bus clock. The wrap is 71.6 s at 60 MHz and 119.3 s at 36 MHz; the kernel re-arms at 7/8 of that.
- A one-shot cannot be missed, so no re-check is needed. It fires LDVAL + 1 clocks after the start, so never early.
- Clearing the flag does not clear an interrupt already pending in the NVIC. The kernel tolerates the extra call: it reads the
  clock and re-arms [R: `s-bbtime.adb`].
- PIT2 and PIT3 stay free for the HAL. Document that PIT0/1 and MCR belong to the runtime.
- HAL code that changes the bus clock breaks `Ada.Real_Time`. Say so in the README.

### 6.5 Loading

`teensy_loader_cli --mcu=TEENSY32` (or `TEENSY35`, `TEENSY36`) `-w -v image.hex`, addresses from 0.

## 7. Profiles

| | light | light-tasking | embedded |
|---|---|---|---|
| Teensy 4.0, 4.1 | yes | yes | yes |
| Teensy 3.5, 3.6 | yes | yes | yes |
| Teensy 3.2 (64K RAM) | yes | yes | yes, if the measured size allows; state it |
| nRF52840, nRF52833 | yes | yes | yes |
| SAMD51 (192K RAM on J19) | yes | yes | yes |
| SAMD21 (32K RAM) | yes | yes | no |

`embedded` needs exception propagation, so an unwinder and C library parts. Its proposal belongs to the shared Cortex-M plan;
nothing here was built for it. Interrupt stack 2K, default task stack 4K, both configurable.

## 8. SPARK

- Pure functions for divider choice and checks: PLL output, bus and flash limits, DCDC code. Postconditions with the rated limits.
- Alarm arithmetic: `Passed (Start, Now, Ticks)`, PIT reload value, `not CVAL`. Prove for all 2**32 values, including the wrap.
- NVIC priority mapping for 2, 3 and 4 bits: monotone, and each Ada priority maps back to itself.
- Register access and assembler stay outside (`SPARK_Mode => Off`) behind thin procedures with contracts.
- State in the README what is proved. Start files and the context switch are not.

## 9. Short plans

### 9.1 nRF52840 and nRF52833 (micro:bit v2)

Take the bb-runtimes nRF52 code (`src/shared/s-bbbosu__nrf52.adb`, `src/arm/nordic/nrf52/`). The 16.1.0 release of
community-bb-runtimes is the same kernel plus configuration: a diff against the FSF build shows no fix in the alarm logic [R].
Take from it: `Time_Base` (RTC0, RTC1, RTC2; IRQ 11, 17, 36), `LFCLK_Src`, `Use_Reset_Pin`, `Use_SWO_Trace`,
`Interrupt_Stack_Size`. The default RTC2 leaves RTC0 to a Nordic SoftDevice.

Changes needed:

1. **nRF52833 clock.** `setup_board.adb` uses `LFCLK_Source = Synth` with `Use_HFXO = False`. Real time then follows the internal
   RC oscillator. Start the 32 MHz crystal, or use the calibrated RC source. micro:bit v2 has no 32 kHz crystal [I].
2. `NVIC_Priority_Bits` is 4 in `s-bbpara__nrf52.ads`; the hardware has 3 [R: SVD]. Correct it.
3. `Use_SWO_Trace` and `Use_Reset_Pin` default to False. They claim pins and write UICR, which the runtime should not do unasked.
4. 32-bit copy and clear loops (3, item 5).
5. Resolution is 30.5 us (32768 Hz). State it. A TIMER-based option can come later.
6. Linker variants: whole flash (1024K/256K and 512K/128K), and one for the Adafruit bootloader. That bootloader sits at 0xF4000
   (nRF52840) or 0x74000 (nRF52833) [R]. The application start behind the MBR or a SoftDevice (0x1000 or 0x26000) is from
   memory [I]; check it against the bootloader before release.

Test: Renode `nrf52840.repl` with RTC0..2. For the nRF52833 copy it with 512K/128K. QEMU `microbit` is the nRF51, not this chip.
The micro:bit v2 is the easiest board for the user: drag and drop over USB, with a debugger on board.

### 9.2 SAMD51 (Feather M4, ATSAMD51J19A)

M4F, **3** priority bits, IRQs 0..135. Own `System` spec as for nRF52. Flash 512K (J19), RAM 192K.
Link at **0x4000** behind the UF2 bootloader [R: Arduino linker script], or at 0.

- Clock 120 MHz [R, facts from the Arduino core]: XOSC32K (OSC32KCTRL `0x40001400` +0x14) or internal; DFLL48M; a generator at 1 MHz
  (GCLK5 there); DPLL0 (OSCCTRL `0x40001000` +0x30 CTRLA, +0x34 RATIO, +0x38 CTRLB, +0x3C SYNCBUSY, +0x40 STATUS) with
  LDR = 119; wait for CLKRDY and LOCK; then GCLK0 := DPLL0. Clock cache on: CMCC `0x41006008` := 1.
- Alarm: TC0 and TC1 as one 32-bit counter, `0x40003800`, IRQ 107. MCLK APBAMASK `0x40000814` bits 14 and 15; GCLK channel 9.
  COUNT32: CTRLA +0, CTRLBSET +5, INTENSET +9, INTFLAG +0xA, SYNCBUSY +0x10, COUNT +0x14, CC0 +0x1C.
  A read needs the READSYNC command and a wait for SYNCBUSY; measure what that costs.
  Clock the counter from a crystal-based generator at a fixed rate.
- Test: `atsamd51g19a.repl` exists. A search for TC and RTC in it found no timer, so write a TC model with the synchronisation delays.

### 9.3 SAMD21 (Arduino Zero, Feather M0, ATSAMD21G18A)

M0+, `thumbv6m-none-eabi -mcpu=cortex-m0plus`, **2** priority bits, IRQs 0..27, 256K/32K. Link at **0x2000** behind the bootloader [R].
ARMv6-M path of the kernel (`Is_ARMv6m`), shared with RP2040. No BASEPRI, so interrupt priorities work differently: follow RP2040.

- Clock 48 MHz [R, facts]: NVMCTRL CTRLB `0x41004004` one wait state **first**; XOSC32K; DFLL48M in closed loop
  (SYSCTRL `0x40000800`: PCLKSR +0xC, XOSC32K +0x14, DFLLCTRL +0x24, DFLLVAL +0x28, DFLLMUL +0x2C); GCLK0 := DFLL48M
  (GCLK `0x40000C00`).
- Alarm: TC4 with TC5 as a 32-bit counter, `0x42003000`, IRQ 19. PM APBCMASK `0x40000420` bits 12 and 13; GCLK id 28.
  COUNT32: CTRLA +0, READREQ +2 (RCONT bit 14 for continuous reading), INTENSET +0xD, INTFLAG +0xE, STATUS +0xF, COUNT +0x10, CC0 +0x18.
- Test: Renode `atsamd21j17d-aft.repl` has `SAMD21_Timer` at `0x42003000` on IRQ 19, exactly this counter. Whether the model
  supports the 32-bit mode was not checked.

## 10. Tests

### 10.1 In CI, without a board

1. **Images.** Python check of every ELF: boot block, IVT, 0x400 field, alignment, sizes, no undefined symbols, no UART address in code.
2. **Host proofs and unit tests** for section 8.
3. **Renode** 1.17.1 portable (sha256 `ac94177678f0ad8f76f0a95bb1b8ad666b448d9a71545b1a06c80b3a847f8d9c`). Start it as
   `renode --disable-xwt --console -e 'i @script' < /dev/null`. Results go to a fixed RAM block that the script reads.
   - Teensy 4 overlay [M]: `using "platforms/cpus/imxrt1064.repl"`; `gpTimer1: frequency: 24000000`; own `gpTimer2` at `0x401F0000`
     on IRQ 101; `flex_spi: @ sysbus 0x402A8000` and plain memory at `0x60000000`, since the original maps that range as SPI commands
     and code cannot run there. Then set `cpu VectorTableOffset` from the IVT, in place of the ROM.
   - Limits of the GPT model: it ignores the clock source, prescaler and WAITEN, and restart mode did not repeat in the test.
   - Kinetis: copy `nxp-k6xf.repl` **without** its last lines, which load an SVD from a host that is not reachable here.
     Add the PIT and WDOG models from `R/p4/k66/KinetisModels.cs` [M].
   - Do not use the MCG model for the clock code. In `K6xF_MCG` OSCINIT0 is only a tag, so the wait in 6.3 step 2 would hang, and LOCK0
     does not follow the PLL [R]. Write a strict MCG model that reports an error for a forbidden step.
   - Add to the models: an error for access to a peripheral whose clock gate is off. That covers the known gap in `rts-spikes/EMULATORS.md`.
4. **Fault tests** that must fail: no watchdog unlock, alarm IRQ off by one, `.flashconfig` moved. A test that never fails proves little.
5. **Test program**: the one from section 3, plus idle time with WFI, `delay until` across the 32-bit wrap (start the counter near the
   end), nested interrupts at two priorities, an exception with the FIFO message, and FP use in a handler.
6. **QEMU** 8.2.2 has no machine for any chip here [M: `-M help`]. `mps2-an500` is a second M7 for kernel tests with another alarm unit.

### 10.2 On the user's boards

The user offered to run images. Send one HEX per step with a visible result on the LED (pin 13), since there is no UART:

1. LED blinks from start code alone: boot block, FSEC, watchdog.
2. Blink at 1 Hz for 60 s against a watch: clock and alarm rate.
3. Same with idle time in WFI: CLPCR on Teensy 4.
4. Self-test, result as blink code: section 3 program, caches off, then on.
5. Power cycle and button reload after each step.

Teensy 4 LED: GPIO_B0_03, GPIO2 bit 3. The test programs drive the pin themselves; the runtime does not.
Before step 1 on Kinetis, check bytes 0x400..0x40F of the HEX file.

### 10.3 Cannot be tested without a board

ROM acceptance of the boot block and IVT; loader acceptance of CSF = 0 and of FSEC; FlexRAM division; DCDC and PLL; watchdog timing;
HSRUN; WFI with CLPCR; caches, MPU and write-buffer effects; clock gates (only as far as the own models go); real clock accuracy.
Until a board has run, mark these runtimes **simulator-tested**, not production-ready.

## 11. Steps

1. Shared Cortex-M part with the alarm as its own unit; helpers; `light` and `light-tasking` for the two prototype layouts; Renode tests in CI.
2. nRF52840 and nRF52833.
3. Teensy 4.1 and 4.0: boot block, start, clock. First images to the user. Then MPU and caches.
4. Teensy 3.6 and 3.5: start, strict MCG model, clock. Images to the user. Then 3.2.
5. `embedded` for all of these, once the shared unwinder exists.
6. SAMD51 and SAMD21, if time remains.

## 12. Open points

- Is a board of each type at hand? It decides which of ranks 2 to 6 can leave the state "simulator-tested".
- Freescale SVD licence: not read. Hand-written register packages avoid the question.
- No personal data (DSGVO) was seen in the sources used for this plan.
