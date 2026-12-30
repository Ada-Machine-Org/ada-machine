# Plan: AVR runtimes (`light` for all ATmega/ATtiny, `light-tasking` from 4 KB RAM)

Reader: the engineer who writes the code. Every statement is marked
**[M]** measured in this research, **[R]** read in source or header, **[I]** inferred, not tested.

Research folder (called `$A` below): `<work>/research/avr`

## 0. Result in short

1. **[M]** The unmodified GNAT 16.1 `light` sources work on AVR. 222 files compile for avr2, avr25, avr31, avr35, avr4, avr5, avr51, avr6 and xmega3. The 3 that do not are subunits that never compile alone. Images ran on ATtiny13, ATtiny85, ATtiny2313, ATmega8, ATmega328P, ATmega1284P and ATmega2560. Do not port the old `avrada_rts` files; take only ideas from them.
2. **[M]** The Ravenscar/Jorvik kernel of GNAT 16.1 runs on AVR: 3 tasks, `delay until`, protected entries, an attached interrupt handler that releases a task. ATmega1284P (2-byte PC) in simavr, ATmega2560 (3-byte PC) in simavr and QEMU. 134 simulated seconds without a lost event.
3. **[M]** A program with three tasks (256-byte stacks), 256 bytes main stack and three protected objects needs 3572 bytes RAM altogether, so the 4 KB floor is right.
4. **[M]** **LLVM 21.1.8 and GNAT-LLVM miscompile Ada for AVR in five ways** (section 2). Nothing is dependable before they are fixed. A tested backport is ready: `$A/llvm-21.1.8-avr-backport.patch`. It applies cleanly to our tree.
5. ATtiny11, 12, 15 and 28 have no RAM. They cannot run Ada (or C) at all.

## 1. Order of work

1. Compiler: apply the backport, merge `embedded-targets` of gnat-llvm (section 2).
2. Generator: device table to device layer (sections 3 and 4).
3. Helper library per architecture (section 5).
4. `light` (section 6), tests, CI.
5. `light-tasking` (section 7), tests, CI.
6. README section 10 (section 10).

## 2. Compiler defects: must be fixed first

| # | Defect | Effect | Evidence | Fix |
|---|---|---|---|---|
| C1 | GNAT-LLVM creates functions in address space 0. `AVRAsmPrinter::lowerConstant` writes `pm()` only for address space 1 | Function addresses in static data are byte addresses instead of word addresses. Protected entry tables, constant access-to-subprogram and dispatch tables jump to the wrong place | [M] `workers__irqTA` had `R_AVR_16`; the call landed in `workers___elabs`. clang gives `R_AVR_16_PM` | In the backport (own change, no upstream commit). Better in addition: create functions in the program address space in GNAT-LLVM |
| C2 | 16-bit atomic load may use Z as pointer and result: `ldd r30,Z+0; ldd r31,Z+1` | Wrong value for `pragma Atomic` 16-bit objects | [M] raised a false `Program_Error` in `Ada.Real_Time.Delays.Delay_Until` | LLVM 8cd967345, needs 4a84f1055 |
| C3 | Incoming stack arguments are read one byte too low on devices with 3-byte PC | Any routine with many parameters fails on ATmega2560/2561/256RFR2/2564RFR2 | [M] `ldd r24,Y+5` where Y+6 is right; `Float'Image` printed endless zeros | LLVM 5b48a3040 |
| C4 | A dynamically sized object starts at SP, one byte too low | The next push or call overwrites its first byte | [M] `f: ... movw r24,r18; call g`. Also **not fixed in LLVM main** 339a40007ac7 [R] | Patch of the web IDE, `experiments/browser-compiler/patches/llvm-avr-dynamic-alloca.patch` |
| C5 | Machine_Attribute `signal` is ignored | Interrupt routines end with `ret` and save nothing | [R] fixed in gnat-llvm 1829aac6 (`embedded-targets`) | Merge that branch. It also brings 70dc2d0a (-Oz), 971baad8, c85acd70 (TBAA) |

### The backport

`$A/llvm-21.1.8-avr-backport.patch`, 964 lines, SHA-256 `ae2bfe3102b4a8421c41762ed58f0c2d4e068a5b3846e4530dd499a7215a4a90`.
Contents, from LLVM main (Apache-2.0 WITH LLVM-exception):
9f2900799, 4a84f1055, cdcc5d428, 79ea4980b, 8cd967345, 928b14b0b, 1a5376e06, 446eb2c13, 3d43a1c02, da074f263, d83fc3c14, 5b48a3040 (without the `RETURNADDR` and xmega device parts), c24830435, 57e4a9225, c035d84e4, plus C1 and C4.

- **[M]** `git apply --check` is clean on `<build>/llvm-work/llvm-project`, which contains the Xtensa commit.
- **[M]** Compiled the patched AVR back end alone and linked it to the released libLLVM 21.1.8. With it, these images run correctly without any workaround: `light` on ATtiny13, ATtiny85, ATmega8, ATmega328P (also the interrupt handler image), ATmega1284P, ATmega2560; `light-tasking` on ATmega1284P (with and without checks, and with RAM limited to 4 KB) and ATmega2560. The interrupt image still sets the `signal` attribute through a wrapper, because C5 is a front-end fix.
- **Not taken**, conflicts, still to be judged: 3c6e3be6d (stack argument stores when Z is clobbered), 50978096c (STD displacement above 63), caf64f6e8, 1e985b6dd, b4c67340b and f0f90203d (atomics). 3c6e3be6d and 50978096c repair wrong code, so port them next.
- LLVM's own AVR regression tests were **not** run on the result.

### Things to know about clang and lld

- **[M]** clang does not define `__AVR_HAVE_SPH__`, `__AVR_SP8__`, `__AVR_HAVE_8BIT_SP__`, `__AVR_HAVE_16BIT_SP__`, `__AVR_HAVE_RAMPZ__`, `__AVR_HAVE_ADIW__`, `__AVR_XMEGA__`, `__AVR_ENHANCED__`, `__AVR_PM_BASE_ADDRESS__`, `__AVR_TINY_PM_BASE_ADDRESS__`, `__AVR_SFR_OFFSET__`. Without `__AVR_HAVE_SPH__`, `lib1funcs.S` writes 0 to the high byte of the frame pointer and 64-bit signed division destroys the stack. Always pass these macros from the device table (`gccmacros` in `$A/proto/mklib.py`; that prototype sets the program memory base to 0x8000 for all xmega3, but megaAVR 0 needs 0x4000).
- **[M]** lld makes a jump thunk for `_GS` relocations to targets at or above 0x20000. It makes none for `R_AVR_16_PM` (function pointer in data): *link error* "out of range", not silent. Remedy: keep the runtime's own text low (`.lowtext` first), document the message. A thunk for `R_AVR_16_PM` in lld is a later improvement.
- **[M]** `rcall`/`rjmp` to a target out of reach is truncated silently by lld 21.1.8 (`rcall .-2`). Use `call`/`jmp` between sections in hand-written assembler on parts that have them.
- **[M]** The LLVM assembler does not accept quoted symbol names in operands. GNAT makes such names (`"a-tags.s.for.ref"`). So compile to objects directly, never through assembler text.
- lld does no linker relaxation. GNU ld is not needed.

## 3. Devices

Source: `llvm/lib/Target/AVR/AVRDevices.td` (199 ATmega/ATtiny) and avr-libc headers. Data: `$A/rows.json` (per device: arch, flash, RAM, vector table size, feature flags, list of [vector number, name]) and `$A/devs.json` (every macro of `avr/io.h`). Reproduce with `extract.py`, `table.py`, `tab.py`, `timers.py`, `regs.py`.

195 devices are usable: avr2 2, avr25 27, avr31 1, avr35 5, avr4 15, avr5 85, avr51 9, avr6 4, xmega3 39, avrtiny 8. "SPH n" means an 8-bit stack pointer. m = ATmega, t = ATtiny. Number of vectors includes reset.

| arch | flash | RAM start | RAM | vectors x bytes | EEPROM | SPH | devices |
|---|---|---|---|---|---|---|---|
| avr2 | 2048 | 0x60 | 128 | 3 x 2 | 128 | n | t22 |
| avr2 | 2048 | 0x60 | 128 | 12 x 2 | 128 | n | t26 |
| avr25 | 1024 | 0x60 | 64 | 10 x 2 | 64 | n | t13 t13a |
| avr25 | 2048 | 0x60 | 128 | 15 x 2 | 128 | n | t25 |
| avr25 | 2048 | 0x60 | 128 | 17 x 2 | 128 | n | t24 t24a |
| avr25 | 2048 | 0x60 | 128 | 19 x 2 | 128 | n | t2313 t261 t261a |
| avr25 | 2048 | 0x60 | 128 | 21 x 2 | 128 | n | t2313a |
| avr25 | 4096 | 0x60 | 256 | 15 x 2 | 256 | y | t45 |
| avr25 | 4096 | 0x60 | 256 | 16 x 2 | 64 | y | t43u |
| avr25 | 4096 | 0x60 | 256 | 17 x 2 | 256 | y | t44 t44a |
| avr25 | 4096 | 0x60 | 256 | 19 x 2 | 256 | y | t461 t461a |
| avr25 | 4096 | 0x60 | 256 | 21 x 2 | 256 | y | t4313 |
| avr25 | 4096 | 0x100 | 256 | 20 x 2 | 64 | y | t48 |
| avr25 | 4096 | 0x100 | 256 | 30 x 2 | 256 | y | t441 |
| avr25 | 8192 | 0x60 | 512 | 15 x 2 | 512 | y | t85 |
| avr25 | 8192 | 0x60 | 512 | 17 x 2 | 512 | y | t84 t84a |
| avr25 | 8192 | 0x60 | 512 | 19 x 2 | 512 | y | t861 t861a |
| avr25 | 8192 | 0x100 | 512 | 20 x 2 | 64 | y | t88 |
| avr25 | 8192 | 0x100 | 512 | 20 x 2 | 512 | y | t87 |
| avr25 | 8192 | 0x100 | 512 | 26 x 2 | 256 | y | t828 |
| avr25 | 8192 | 0x100 | 512 | 30 x 2 | 512 | y | t841 |
| avr31 | 131072 | 0x60 | 4000 | 24 x 4 | 4096 | y | m103 |
| avr35 | 8192 | 0x100 | 512 | 29 x 4 | 512 | y | m8u2 |
| avr35 | 16384 | 0x100 | 512 | 20 x 4 | 512 | y | t167 |
| avr35 | 16384 | 0x100 | 512 | 29 x 4 | 512 | y | m16u2 |
| avr35 | 16384 | 0x100 | 1024 | 28 x 4 | 256 | y | t1634 |
| avr35 | 32768 | 0x100 | 1024 | 29 x 4 | 1024 | y | m32u2 |
| avr4 | 4096 | 0x100 | 512 | 26 x 2 | 256 | y | m48 m48a m48pa m48p |
| avr4 | 4096 | 0x100 | 512 | 27 x 2 | 256 | y | m48pb |
| avr4 | 8192 | 0x60 | 512 | 17 x 2 | 512 | y | m8515 |
| avr4 | 8192 | 0x60 | 512 | 21 x 2 | 512 | y | m8535 |
| avr4 | 8192 | 0x60 | 1024 | 19 x 2 | 512 | y | m8 m8a |
| avr4 | 8192 | 0x100 | 512 | 21 x 2 | 256 | y | m8hva |
| avr4 | 8192 | 0x100 | 1024 | 26 x 2 | 512 | y | m88 m88a m88p m88pa |
| avr4 | 8192 | 0x100 | 1024 | 27 x 2 | 512 | y | m88pb |
| avr5 | 16384 | 0x60 | 1024 | 18 x 4 | 512 | y | m163 |
| avr5 | 16384 | 0x60 | 1024 | 21 x 4 | 512 | y | m16 m16a m161 |
| avr5 | 16384 | 0x100 | 512 | 21 x 4 | 256 | y | m16hva |
| avr5 | 16384 | 0x100 | 1024 | 22 x 4 | 256 | y | m16hva2 |
| avr5 | 16384 | 0x100 | 1024 | 22 x 4 | 512 | y | m165 m165a m165p m165pa |
| avr5 | 16384 | 0x100 | 1024 | 23 x 4 | 512 | y | m169 m169a m169p m169pa |
| avr5 | 16384 | 0x100 | 1024 | 26 x 4 | 512 | y | m168 m168a m168p m168pa |
| avr5 | 16384 | 0x100 | 1024 | 27 x 4 | 512 | y | m168pb |
| avr5 | 16384 | 0x100 | 1024 | 28 x 4 | 512 | y | m162 |
| avr5 | 16384 | 0x100 | 1024 | 29 x 4 | 512 | y | m16hvb m16hvbrevb |
| avr5 | 16384 | 0x100 | 1024 | 31 x 4 | 512 | y | m164a m164p m164pa m16m1 |
| avr5 | 16384 | 0x100 | 1280 | 43 x 4 | 512 | y | m16u4 |
| avr5 | 32768 | 0x60 | 2048 | 20 x 4 | 1024 | y | m323 |
| avr5 | 32768 | 0x60 | 2048 | 21 x 4 | 1024 | y | m32 m32a |
| avr5 | 32768 | 0x100 | 2048 | 22 x 4 | 1024 | y | m325pa |
| avr5 | 32768 | 0x100 | 2048 | 23 x 4 | 1024 | y | m325 m325a m325p m329 m329a m329p m329pa |
| avr5 | 32768 | 0x100 | 2048 | 25 x 4 | 1024 | y | m3250 m3250a m3250p m3250pa m3290 m3290a m3290p m3290pa |
| avr5 | 32768 | 0x100 | 2048 | 26 x 4 | 1024 | y | m328 m328p |
| avr5 | 32768 | 0x100 | 2048 | 29 x 4 | 1024 | y | m32hvb m32hvbrevb |
| avr5 | 32768 | 0x100 | 2048 | 31 x 4 | 1024 | y | m324a m324p m324pa m32c1 m32m1 |
| avr5 | 32768 | 0x100 | 2048 | 45 x 4 | 1024 | y | m328pb |
| avr5 | 32768 | 0x100 | 2048 | 51 x 4 | 1024 | y | m324pb |
| avr5 | 32768 | 0x100 | 2560 | 38 x 4 | 1024 | y | m32u6 |
| avr5 | 32768 | 0x100 | 2560 | 43 x 4 | 1024 | y | m32u4 |
| avr5 | 40960 | 0x100 | 2048 | 23 x 4 | 512 | y | m406 |
| avr5 | 65536 | 0x100 | 4096 | 23 x 4 | 2048 | y | m645 m645a m645p m649 m649a m649p |
| avr5 | 65536 | 0x100 | 4096 | 25 x 4 | 1024 | y | m64hve m64hve2 |
| avr5 | 65536 | 0x100 | 4096 | 25 x 4 | 2048 | y | m6450 m6450a m6450p m6490 m6490a m6490p |
| avr5 | 65536 | 0x100 | 4096 | 28 x 4 | 2048 | y | m644 |
| avr5 | 65536 | 0x100 | 4096 | 31 x 4 | 2048 | y | m644a m644p m644pa m64c1 m64m1 |
| avr5 | 65536 | 0x100 | 4096 | 35 x 4 | 2048 | y | m64 m64a |
| avr5 | 65536 | 0x200 | 8192 | 57 x 4 | 4096 | y | m640 |
| avr5 | 65536 | 0x200 | 8192 | 77 x 4 | 2048 | y | m64rfr2 m644rfr2 |
| avr51 | 131072 | 0x100 | 4096 | 35 x 4 | 4096 | y | m128 m128a |
| avr51 | 131072 | 0x100 | 16384 | 35 x 4 | 4096 | y | m1284 m1284p |
| avr51 | 131072 | 0x200 | 8192 | 51 x 4 | 4096 | y | m1281 |
| avr51 | 131072 | 0x200 | 8192 | 57 x 4 | 4096 | y | m1280 |
| avr51 | 131072 | 0x200 | 16384 | 72 x 4 | 4096 | y | m128rfa1 |
| avr51 | 131072 | 0x200 | 16384 | 77 x 4 | 4096 | y | m128rfr2 m1284rfr2 |
| avr6 | 262144 | 0x200 | 8192 | 51 x 4 | 4096 | y | m2561 |
| avr6 | 262144 | 0x200 | 8192 | 57 x 4 | 4096 | y | m2560 |
| avr6 | 262144 | 0x200 | 32768 | 77 x 4 | 8192 | y | m256rfr2 m2564rfr2 |
| tiny | 512 | 0x40 | 32 | 10 x 2 | 0 | y | t4 |
| tiny | 512 | 0x40 | 32 | 11 x 2 | 0 | y | t5 |
| tiny | 1024 | 0x40 | 32 | 10 x 2 | 0 | y | t9 |
| tiny | 1024 | 0x40 | 32 | 11 x 2 | 0 | y | t10 |
| tiny | 1024 | 0x40 | 32 | 16 x 2 | 0 | y | t102 t104 |
| tiny | 2048 | 0x40 | 128 | 17 x 2 | 0 | y | t20 |
| tiny | 4096 | 0x40 | 256 | 18 x 2 | 0 | y | t40 |
| xmega3 | 2048 | 0x3f80 | 128 | 26 x 2 | 64 | y | t202 t204 t212 t214 |
| xmega3 | 4096 | 0x3f00 | 256 | 26 x 2 | 128 | y | t402 t404 t406 t412 t414 t416 t417 |
| xmega3 | 8192 | 0x3c00 | 1024 | 36 x 4 | 256 | y | m808 |
| xmega3 | 8192 | 0x3c00 | 1024 | 40 x 4 | 256 | y | m809 |
| xmega3 | 8192 | 0x3e00 | 512 | 26 x 2 | 128 | y | t814 t816 t817 |
| xmega3 | 8192 | 0x3e00 | 512 | 31 x 2 | 128 | y | t804 t806 t807 |
| xmega3 | 16384 | 0x3800 | 2048 | 30 x 4 | 256 | y | t1624 t1626 t1627 |
| xmega3 | 16384 | 0x3800 | 2048 | 31 x 4 | 256 | y | t1614 t1616 t1617 |
| xmega3 | 16384 | 0x3800 | 2048 | 36 x 4 | 256 | y | m1608 |
| xmega3 | 16384 | 0x3800 | 2048 | 40 x 4 | 256 | y | m1609 |
| xmega3 | 16384 | 0x3c00 | 1024 | 31 x 4 | 256 | y | t1604 t1606 t1607 |
| xmega3 | 32768 | 0x3000 | 4096 | 36 x 4 | 256 | y | m3208 |
| xmega3 | 32768 | 0x3000 | 4096 | 40 x 4 | 256 | y | m3209 |
| xmega3 | 32768 | 0x3400 | 3072 | 30 x 4 | 256 | y | t3224 t3226 t3227 |
| xmega3 | 32768 | 0x3800 | 2048 | 31 x 4 | 256 | y | t3216 t3217 |
| xmega3 | 49152 | 0x2800 | 6144 | 36 x 4 | 256 | y | m4808 |
| xmega3 | 49152 | 0x2800 | 6144 | 40 x 4 | 256 | y | m4809 |

Notes
- Vector size is 4 bytes on parts with `jmp`, else 2. Exception: xmega3 parts with 4 or 8 KB flash (ATtiny2xx/4xx/8xx) use 2; ATmega808/809 use 4.
- ATmega325PA: the header says 88 bytes, all siblings 92. Check with the data sheet; use 92 until then **[I]**.
- ATmega103 has 4000 bytes RAM, below the floor: `light` only.
- Flash in data space (constants need no RAM): ATtiny 0/1/2 at **0x8000**, megaAVR 0 at **0x4000**, avrtiny at **0x4000** [R] `MAPPED_PROGMEM_START`.

### Devices for `light-tasking` (42 with 4096 bytes or more; the ATmega64HVE and 64HVE2 are left out)

atmega64 64a 128 128a 640 1280 1281 2560 2561 644 644a 644p 644pa 1284 1284p 645 645a 645p 649 649a 649p 6450 6450a 6450p 6490 6490a 6490p 64c1 64m1 64hve 64hve2 64rfr2 644rfr2 128rfa1 128rfr2 1284rfr2 256rfr2 2564rfr2 3208 3209 4808 4809. No ATtiny qualifies (maximum 3 KB).

### Timer registers (data-space addresses) [R]

Interrupt = vector number of `TIMERn_COMPA`. All match-A bits are OCIEnA = OCFnA = bit 1, except the old ATmega64/128 group.

| Timer | Devices | TCCRA | TCCRB | TCNT | OCRA | TIMSK | TIFR | bit | vector |
|---|---|---|---|---|---|---|---|---|---|
| 1 | 645* 649* 6450* 6490* 64hve* | 80 | 81 | 84 | 88 | 6F | 36 | 1 | 7 |
| 1 | 64c1 64m1 | 80 | 81 | 84 | 88 | 6F | 36 | 1 | 12 |
| 1 | 644* 1284* | 80 | 81 | 84 | 88 | 6F | 36 | 1 | 13 |
| 1 | 640 1280 1281 2560 2561 all rfa1/rfr2 | 80 | 81 | 84 | 88 | 6F | 36 | 1 | 17 |
| 3 | 1284 1284p 640 1280 1281 2560 2561 rfa1/rfr2 | 90 | 91 | 94 | 98 | 71 | 38 | 1 | 32 |
| 4 | 640 1280 1281 2560 2561 rfa1/rfr2 | A0 | A1 | A4 | A8 | 72 | 39 | 1 | 42 |
| 5 | as timer 4 | 120 | 121 | 124 | 128 | 73 | 3A | 1 | 47 |
| 1 | 64 64a 128 128a | 4F | 4E | 4C | 4A | 57 | 56 | 4 | 12 |
| 3 | 64 64a 128 128a | 8B | 8A | 88 | 86 | 7D | 7C | 4 | 26 |

ATmega640/1280/1281/2560/2561 and the rf parts have all four. ATmega64HVE/HVE2 are battery-management parts: the header gives these addresses, but Timer1 has 8 bits, or 16 with the bit `TCW1`, so there is no `light_tasking` for them; check the timer's modes in the data sheet before enabling tasking there **[I]**.

megaAVR 0 (3208 3209 4808 4809): TCA0 `CTRLA` 0A00, `INTCTRL` 0A0A, `INTFLAGS` 0A0B, `CNT` 0A20, `PER` 0A26, `CMP0` 0A28, vector 9 (`TCA0_CMP0`). RTC `CTRLA` 0140, `STATUS` 0141, `INTCTRL` 0142, `INTFLAGS` 0143, `CLKSEL` 0147, `CNT` 0148, `PER` 014A, `CMP` 014C, vector 3.

### Sleep and watchdog registers

Full grouping by `python3 -I $A/regs.py`. Main groups: SMCR 0x53 with SE = bit 0 (newer ATmega, ATtiny87/167/828, 48/88); MCUCR 0x55 with SE = bit 5 (ATtiny13/x4/x5/x61/2313, m64, m128, m162, m8515), bit 7 (m8, m32, m323), bit 6 (m16, m163, m8535); ATtiny1634: MCUCR 0x56 bit 4. avrtiny: SMCR 0x5A bit 0. xmega3: SLPCTRL 0x0050.

## 4. Device layer: one generated folder per device

Generator: one Python script in the repo, input a committed JSON made from `rows.json`, output committed too (issue #42: origin written into each file). Per device:

| File | Content |
|---|---|
| `s-bbmcpa.ads` | Number_Of_Interrupts, RAM/flash sizes, feature flags, timer descriptions, SE location |
| `a-intnam.ads` | vector names from avr-libc, `constant Interrupt_ID := <vector number>` |
| `device.inc` | macros for the shared assembler files: RAM end, vector count and size, flash size, SFR addresses, the gcc macros of section 2 |
| `memory.ld` | MEMORY block only; it includes the shared script |

Shared per architecture: `start.S`, `kernel.S`, `sections.ld`, `libavr-<arch>.a`. lld merges only objects with the same architecture flag, so keep one library per architecture: avr2 avr25 avr31 avr35 avr4 avr5 avr51 avr6 avrxmega3 avrtiny, and for avr2/avr25 a second one for parts with an 8-bit stack pointer (`lib1funcs.S` depends on it).

### Start-up sequence (working prototype: `$A/proto/rt/start.S`)

1. Vector table in `.vectors` at 0: `jmp`/`rjmp __gnat_reset`, then one entry per vector to `__vector_N`.
2. `__vector_N` is **weak** and points to stub N. A user handler exported as `__vector_N` with `signal` replaces it. **[M]** for ATmega328P vector 16.
3. Reset: `clr r1`; SREG := 0; SP := last RAM byte (`__stack_end - 1`, high byte only with SPH); EIND := 0 where present.
4. **Watchdog [I]**: save MCUSR, clear WDRF, switch the watchdog off. On newer parts the watchdog stays on with 15 ms after a watchdog reset, so without this a reset by watchdog loops for ever. Keep the saved value for the application.
5. Copy `.data` from flash: `elpm` with RAMPZ above 64 KB, `lpm Z+` with LPMX, plain `lpm` otherwise. Set RAMPZ back to 0.
6. Clear `.bss`. Leave `.noinit`.
7. `call main` (written by gnatbind). After return: `cli`, `sleep` in a loop (`__gnat_park`).
8. Define `__do_copy_data` and `__do_clear_bss` as absolute 0; LLVM refers to them in every object with data.

avrtiny uses r16/r17 instead of r0/r1 and has no `adiw`, `lpm`, `movw` and `sbiw`: the assembler needs its own branch for it.

Entry symbol in the linker script is `__vectors` (address 0); QEMU refuses another value **[M]**.

### Linker layout for lld (working prototype: `$A/proto/rt/avr.ld`)

- flash at 0: `.vectors`, `.progmem*`, `.init.start`, `.lowtext*` (kernel, thread start), `.text*`; then the load image of `.data`.
- RAM at 0x800000 + RAM start: `.data` with `.rodata` (classic parts), `.bss`, `.noinit`, heap, stack at the end.
- `__heap_start`, `__heap_end`, `__stack_start`, `__stack_end`; `ASSERT(__heap_start <= __heap_end)`. **[M]** a program too large for RAM is refused at link time (ATtiny13, ATtiny2313 with checks on).
- xmega3 and avrtiny **[I]**: put `.rodata` at 0x800000 + mapping base + load address and do not copy it.
- EEPROM 0x810000, fuses 0x820000, lock 0x830000 as separate sections **[I]**.

## 5. Helper library

| Part | Source | Remarks |
|---|---|---|
| Integer multiply/divide 8 to 64 bit, `__negdi2`, prologue/epilogue helpers | GCC 16.1 `libgcc/config/avr/lib1funcs.S`, commit 6afcc4f6 | Remove `.func`/`.endfunc`, and the duplicate label `__muldi3_6:`. **[M]** all modules LLVM needs assemble on one device or more of avr2, avr25, avr31, avr35, avr4, avr5, avr51, avr6, xmega3; on avrtiny `_mulpsi3` and `_mulsi3` fail, so 32-bit multiplication needs work there |
| Single float | avr-libc `libm/fplib`, commit 86f504ec | Needs `config.h` (empty) and stubs for `avr/version.h`, `avr/builtins.h`. LLVM rejects `lo8(-N)`/`hi8(-N)`: rewrite as `((-(N)) & 0xff)`. **[M]** 73 of 74 files then assemble (all 74 on avrtiny); `hypot.S` line 132 needs `& 0xff` |
| Long_Float | compiler-rt soft float, with 64-bit double | `Long_Float` is 64-bit in GNAT-LLVM [M]. Not built yet. Leave out Long_Elementary_Functions (no 64-bit libm) |
| memcpy, memmove, memset, memcmp | the runtime's `s-mem*.adb` | |

Do **not** use compiler-rt's integer division: LLVM calls `__udivmodsi4` with GCC's register convention [R].

**[M]** Results checked on the simulator: 64-bit division, remainder, product and shift, 32-bit signed and unsigned, float to integer, `Float'Image`.

## 6. `light`

Base: `light-cortex-m0/gnat` of the generated 16.1 runtimes, or the same files from GCC 16.1 `gcc/ada/libgnat`. Prototype: `$A/proto/light`.

| File | Change |
|---|---|
| `system.ads` | takes `Word_Size` and `Address` from Standard: no change needed. Integer 16, Long_Integer 32, Address 16, Long_Long_Integer 64, Duration 64 |
| `s-textio.adb` | body over `Console_FIFO` (D15). Size 0 is the default on AVR: then no object at all. Never a UART |
| `a-textio.adb` | generic version |
| `s-macres.adb` | watchdog reset, after `cli`; xmega3: `RSTCTRL.SWRR` 0x0041 with CCP 0x0034 := 0xD8 |
| `s-bbarat.ad[sb]` | PRIMASK becomes SREG, bit I (0x80) clear = disabled; `cpsid`/`cpsie` become `cli`/`sei` |
| `a-elchha.adb` | second version without text for parts below 1 KB RAM: with checks and messages on, the texts lie in RAM and the small program links neither for ATtiny13 (flash and RAM) nor for ATtiny2313 (RAM) **[M]** |
| `s-atocou`, `s-atopri` | call 4-byte `__sync_*` routines that do not exist. Leave out, or write over `cli` |
| removed | `s-semiho`, `s-sgshca`, all ARM `.S` |

avrtiny (32 to 256 bytes RAM): 158 of 225 files compile **[M]**. The rest are packed arrays, `'Image` and `'Value`. Ship a reduced list: `ada`, `system`, `interfac`, `a-except`, `a-elchha`, `s-maccod`, `s-stoele`, `s-memcop`, `s-memset`, `s-bitops`, `machcode`, `g-souinf`, `Ada.Unchecked_*`.

`Console_FIFO`: the spike's package is the start (`ada-machine-spikes/avrada_rts/gnat/console_fifo.ad[sb]`). Index type `mod 2**8` where the size is at most 128, so reads and writes of an index are single instructions. A size that is not 0 or a power of two must stop the compiler (`Compile_Time_Error`, issue #39).

**[M]** Sizes, `-Os -gnatp`: a program that reads a table and writes a port needs 286 bytes flash on ATtiny13, 310 on ATtiny85, 326 on ATmega8. With all checks and messages: 1146 bytes flash and 163 bytes RAM on ATmega8.

## 7. `light-tasking`

Base: `light-tasking-microbit/gnarl` (single interrupt priority, no BASEPRI). Prototype: `$A/proto/tk`, ATmega2560 differences in `$A/proto/tk2560`.

### Files to write

| File | Content |
|---|---|
| `s-bbpara.ads` | Interrupt_Range 1 .. N, Context_Buffer_Capacity 1, Trap_Vectors 1, Interrupt_Stack_Size, Interrupt_Sec_Stack_Size 16 |
| `s-bbbopa.ads` | CPU_Frequency, Timer, Prescaler from the crate configuration; Clock_Frequency = CPU_Frequency / Prescaler |
| `s-bbcppr.ad[sb]` | Context_Buffer = 1 word (saved SP), alignment 1; cli/sei; Enable_Interrupts leaves I clear for Interrupt_Priority'Last |
| `s-bbcpsp.ads` | Stack_Alignment 1 |
| `s-bbbosu.ad[sb]` | Timer_Interval `mod 2**16`; timer, sleep |
| `s-bbtime.adb` | see below |
| `kernel.S` | interrupt entry, context switch, first frame, thread start |

### Changes in taken files

- `s-parame.ads`: Default_Stack_Size 256, Minimum_Stack_Size 64, Runtime_Default_Sec_Stack_Size 64.
- `s-taprop.adb`: idle stack 2048 becomes 96. **[M]** 43 bytes are used.
- `a-reatim.adb`: `Duration_Units : Positive` and `Mul_Div (M : Natural; D : Positive)` overflow with 16-bit Integer: make them Long_Long_Integer.
- Leave out `s-bcpcst` (32-bit address constant), `s-sssita` (it defines `__gnat_get_secondary_stack` twice with `s-taskin`), `a-extiin`.
- `s-tpobop.adb` reads `Run_Time_Restrictions`, which brings 250 bytes of RAM, and the binder adds two tables of 100 bytes **[M]**. The queue length limit is known from the profile: replace the test by it and save about 550 bytes **[I]**.

### Clock and alarm

- 16-bit timer in normal mode, never stopped, never written. `TCNT` is the clock, match A is the alarm. No periodic tick: the next alarm is at most 7/8 of a period away.
- 16 MHz / 64: 4 us per tick, 262 ms per period.
- Keep the clock base as **one 64-bit value**, replace its low 16 bits by TCNT and add 65536 if TCNT is lower. The original (32-bit period count + 16 bit) covers only 35 years at 4 us; RM D.8(30) wants 50.
- The original reads the clock without lock and relies on `pragma Atomic` for 32-bit components. AVR cannot do that. Read SREG, `cli`, read base and TCNT, restore SREG.
- `Set_Alarm`: write OCR := TCNT at start + Ticks, clear the flag, then read TCNT again; if the time has passed, choose a later value and repeat. Otherwise a short delay lasts a full period. Code in `$A/proto/tk/s-bbbosu.adb`.
- 16-bit timer registers use the shared TEMP byte: access only with interrupts off.
- TIMSK and TIFR of ATmega64/128 are shared by several timers: read-modify-write of TIMSK only with interrupts off; write only the own bit to TIFR.

### Timer choice

Configuration `Tick_Timer`, one enumeration type per device with the timers that exist. An unknown value must not compile (issue #39).
Default: highest of 5, 4, 3 that exists, because Arduino-style code uses Timer 1 for servo and PWM; else Timer 1. On ATmega1284P Timer 3, on ATmega2560 Timer 5, on ATmega64/128 Timer 3, on ATmega645/649/64M1 Timer 1. megaAVR 0: TCA0 with PER = 0xFFFF and CMP0; RTC (32768 Hz, runs in standby) as second choice. A single TCB cannot be free-running clock and alarm at once.
Prescaler configurable: 8, 64, 256, 1024. The runtime does not touch the clock system. megaAVR 0 starts at 16 or 20 MHz divided by 6, so CPU_Frequency has no safe default there: require it.

### Interrupts

- One interrupt priority: `Interrupt_Priority'First = 'Last`. Handlers run with interrupts off and do not nest.
- Interrupt_ID = vector number.
- Vectors without user routine go to stub N = `rcall __gnat_irq_common`; N follows from the return address. 2 bytes flash per vector.
- Entry (see `kernel.S`): save r0, r1, r18 to r31, SREG, RAMPZ if flash is above 64 KB. The stub's return address slot is reused for registers. Read the low byte of that address before overwriting. Switch to the interrupt stack, call `Interrupt_Wrapper (N)`, switch back, call the context switch if `first_thread_table /= __gnat_running_thread_table`, restore, `reti`.
- A routine that exports `__vector_N` itself bypasses the kernel. It must not call protected operations. Say so in the manual.

### Context switch

Push r2 to r17, r28, r29; save SP in the thread descriptor (offset 0); running := first; load SP; pop; `ret`. Called with interrupts off. 18 bytes of registers plus 2 or 3 bytes return address. The first frame holds the start routine (3 bytes with hh8 = 0 on ATmega256x, so it must lie in `.lowtext`), PC in r2:r3, argument in r4:r5. Thread start: `clr r1`, enable interrupts through `Enable_Interrupts (Active_Priority)`, `icall`.

### Idle

`sleep` does nothing unless SE is set. Set SE with mode idle in `Initialize_Board`; the timer runs on in idle mode only. The prototype does not set it, and simavr does not notice: test on a board.

### Stack overflow **[I]**

AVR has no guard. Put a pattern into the lowest two bytes of each task stack and check it in the context switch and after an interrupt; on mismatch call the last chance handler. Off by configuration.

### Measured on ATmega1284P, 16 MHz, simavr **[M]**

| | |
|---|---|
| Context switch, pure | 96 cycles (6 us) |
| Interrupt stub to protected handler | 223 to 232 cycles (about 14 us) |
| Longest time with interrupts off, 3 tasks | 1599 cycles (100 us), alarm interrupt that releases a task |
| Stack used per task (delay, protected call, text) | 91 to 111 bytes |
| Interrupt stack used | 66 bytes |
| Idle task stack used | 43 bytes |
| Program with 3 tasks, 3 protected objects | 14.6 KB code plus 1.1 KB data image in flash |
| RAM with 256-byte stacks, 160 interrupt, 96 idle (run on ATmega1284P with a 4 KB linker limit) | 3316 bytes data and bss, plus 256 bytes main stack = 3572 of 4096 |

At 9600 to 115200 baud an interrupt-off time of 100 us is one character at 100 kbaud: document it and measure it again with 8 tasks.

## 8. Consequences of 16-bit Integer (write into the manual)

- `Milliseconds (N)` and `Microseconds (N)` take Integer: at most 32767. Use `Seconds`, `To_Time_Span` or products.
- `Time_Span / Time_Span` returns Integer: **[M]** raises Constraint_Error above 32767. This is correct Ada.
- Objects above 32767 bytes are not possible.

## 9. Tests

| Level | What | Where |
|---|---|---|
| CI, each device | compile all units, link the small program, compare vector count and RAM limits with the JSON | 195 devices, compile only |
| CI, run | `light` test program | simavr: attiny13, 85, 84, 2313, 1634, atmega8, 328p, 32u4, 128, 1284p, 2560; QEMU `uno`, `mega2560` |
| CI, run | tasking: order of releases, delay accuracy, interrupt to entry, short delays (1 to 3 ticks), 5 minutes simulated time, timing events | simavr atmega64m1, 128, 1280 (not run in this research), 1281, 1284p, 2560; QEMU mega2560 |
| CI, limits | stack use, longest interrupt-off time, switch time, compared with stored bounds (issue #36) | own simavr host program, start: `$A/proto/sim.c` |
| CI, compiler | one test per defect C1 to C5, function pointer above 128 KB, struct of stack arguments | both PC sizes |
| Board (project owner) | watchdog reset, sleep, real clock accuracy | Uno, Mega 2560, 1284P |
| Board, only way | xmega3 (ATtiny1616 or 3217, ATmega4809) and avrtiny (ATtiny10, 102) | no simulator exists for them |

simavr's `sleep` ignores the SE bit [R] `sim_core.c`, so it cannot find a missing SE. It waits in real time while the core sleeps (**[M]** 3.3 simulated seconds took 3.3 s with 0.1 s processor time): set `avr->sleep` to an empty function in the CI program **[I]**.

Mark a runtime "simulator-tested" only for device families that ran; all others "build-only".

SPARK: `Console_FIFO` (prove index safety, drop counting), the alarm arithmetic of `Set_Alarm` and `Clock` as pure functions over `mod 2**16`, the vector and range tables as static checks. The assembler files stay outside. GNATprove must be run with a 16-bit target description (`-gnateT`). Nothing was proved in this research.

## 10. README section 10 changes (line numbers of rts 20e2408)

- 643 profile table: replace the ZFP row by "light: all ATtiny/ATmega with RAM" and "light-tasking: ATmega with 4 KB RAM or more"; ZFP disappears.
- 666 table 10.1: "Startup only. No tick" becomes: `light` start-up only; `light-tasking` one 16-bit timer, chosen by configuration, no periodic tick; SREG I bit; sleep.
- 700 (10.2): delete "AVR needs no seam at all because its floor excludes tasking"; AVR now has a core and a generated device layer.
- 714, 748, 1052 (D15): FIFO default 0 on AVR stays.
- 834ff (14.4): check against the measured sizes.
- New: exclusion of ATtiny11/12/15/28 with the reason.

## 11. Licences

| Part | Licence |
|---|---|
| GNAT 16.1 runtime sources, bb-runtimes | GPL-3.0-or-later WITH GCC-exception-3.1 |
| `lib1funcs.S` | GPL-3.0-or-later WITH GCC-exception-3.1 |
| avr-libc `fplib` and headers | modified BSD, 3 clauses; the notice must go with binaries too |
| compiler-rt, LLVM patches | Apache-2.0 WITH LLVM-exception |
| avrada_rts (`Console_FIFO` idea and code) | GPL-3 with GCC exception; some older files GPL-2 with GNAT exception, not taken |
| simavr | GPL-3, test tool only, not shipped |

The device JSON is a list of facts taken from BSD headers; keep the avr-libc notice beside it anyway. Add an SPDX line and origin (repository, commit, path) to each file (issues #18, #42).

## 12. Known limits of this research

- The patched back end ran with IR from the 16.1.7 build in `<build>/tc/llvm`, optimised by its clang, not as one compiler.
- `-gnatp` was used for most images. The tasking program also passed with `-gnata`; it then needs 19.8 KB code and 5 KB constants, which lie in RAM. With checks and messages on, a 4 KB part is too small.
- megaAVR 0, tinyAVR 0/1/2, avrtiny: compiled only. No start-up code was written for them.
- Timing events, `Ada.Execution_Time`, `embedded` profile: not run.
- ATmega64/128 timer layout: read, not run.
- Fork and upstream avrada_rts (c736cc1b) were compared by file only: the fork adds `Console_FIFO`, `s-arit64`, `s-gccbui.adb` and changes `a-except`, `s-memory`, `s-secsta`, `system`.
