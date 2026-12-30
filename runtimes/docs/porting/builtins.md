# Plan: `rts_builtins`, the compiler support library

For the engineer who writes the code. Research only: nothing in `ada-machine`, `gnat-llvm` or `build` was changed.

Marks: **MEASURED** = I built or ran it. **READ** = taken from the named source. **INFERRED** = my conclusion, not tested.

Paths:

- `W` = `<work>/research/builtins` (scratch, can disappear; **copy `W/keep/` first**, it holds the patches, macro headers, file lists, build scripts and the test program)
- `CRT` = `<build>/llvm-work/llvm-project/compiler-rt/lib/builtins`
- `LIBGCC` = `<build>/gcc161/libgcc/config/avr`

No image in this plan ran on a board. All run-time results come from simulators.

## 1. Result in short

1. **Arm, RISC-V, Xtensa: use compiler-rt 21.1.8.** It compiles without a failure for every target, and 39 operations with 300 inputs each match the x86 result, with one exception.
2. **The exception is a real bug.** In 21.1.8 the Cortex-M0+ single-precision add/subtract returns wrong numbers when two subnormals add up to a normal number. It affects RP2040. LLVM main has the fix, 9 lines. Take it.
3. **AVR: do not use compiler-rt alone.** It links and gives wrong answers: its 32-bit division has a different result convention from the one LLVM's AVR back end uses. Use GCC 16.1's `lib1funcs.S` for integers and avr-libc's `fplib` for `Float`. Both assemble with clang after small patches; the bytes we need are the same as from GNU as.
4. **clang's AVR macros are incomplete, and that fails silently.** Without our macro headers the same files assemble into wrong code. The headers are not optional.
5. **`avrtiny` (ATtiny4/5/9/10/20/40/102/104) gets integers up to 32 bits only.** `Float` and 64-bit division do not fit into its flash.
6. **`memcpy` and friends:** Ada bodies on 32/64-bit targets, avr-libc assembler on AVR. The feared recursion did not occur, but `-fno-builtin` stays mandatory.
7. **Atomics are not in compiler-rt in a usable form.** The runtime must supply them; section 6 lists which.

## 2. Crate layout

```
runtimes/rts_builtins/
  alire.toml                    licences: Apache-2.0 WITH LLVM-exception
                                 AND GPL-3.0-or-later WITH GCC-exception-3.1 AND BSD-3-Clause
  rts_builtins.gpr              static library, one object directory per variant
  LICENSES/                     compiler-rt LICENSE.TXT, COPYING3, COPYING.RUNTIME, avr-libc LICENSE
  UPSTREAM.md                   commit ids of section 11, list of patches
  compiler-rt/                  unmodified copy: files of section 3, all *.h and *.inc, arm/, riscv/
  compiler-rt-patched/addsf3.S  from LLVM main, section 4
  avr/
    lib1funcs.S lib1funcs-fixed.S      GCC 16.1 + W/keep/lib1funcs.patch
    int/<name>.S                       about 45 generated wrappers, section 5.3
    noop_func.inc                      empty .func/.endfunc
    macros/<family>.h                  18 files from W/keep/mac
    fplib/*.S  string/*.S  inc/        avr-libc 2.3.2 + W/keep/fplib.patch, empty config.h
    tiny_divmod.c                      ours, avrtiny only
  tests/                        W/keep: vec.c, start files, linker scripts, runners
```

Keep the GCC and avr-libc parts in their own folders, with file headers intact. On non-AVR targets no GPL file is compiled, so those libraries are pure Apache-2.0 WITH LLVM-exception.

### Project file

- Variants: `Target_Variant : (thumbv6m, thumbv7m, thumbv7em_soft, thumbv7em_sp, thumbv7em_dp, thumbv8m_soft, thumbv8m_sp, rv32imc, rv32imac_zb, rv64imac, rv64gc, xtensa_esp8266, xtensa_esp32, xtensa_esp32s3, avr_<family>)`. Set it from the runtime crate, not by the user.
- Use an explicit `Source_Files` list per variant. The Arm folder has files with the same base name as generic C files (`divsi3.S` and `divsi3.c`); two objects of one name collide.
- Compile `C` and `Asm_Cpp` with the bundled `clang`. The bundle has `clang ld.lld llvm-ar llvm-ranlib` but **no `llvm-nm`, `llvm-objcopy`, `llvm-objdump` or `llvm-size`** (MEASURED); CI needs them from elsewhere.
- Never compile this crate with `-flto` (INFERRED: helper calls appear after LTO symbol resolution).
- Link order: application, runtime, `rts_builtins` last. `ld.lld` resolves the cycle `__aeabi_memcpy` -> `memcpy` (in the runtime) without a group. GNU ld would need `--start-group`.

## 3. Arm, RISC-V, Xtensa: files and switches

### Switches for all

```
-O2 -ffreestanding -fno-builtin -ffunction-sections -fdata-sections -fomit-frame-pointer
-fvisibility=hidden -DVISIBILITY_HIDDEN -std=c11 -I<crate>/compiler-rt
```

### Per variant (MEASURED: 0 compile failures in every row)

| Variant | Switches | Chips |
|---|---|---|
| thumbv6m | `--target=thumbv6m-none-eabi -mcpu=cortex-m0plus -mfloat-abi=soft` | RP2040 |
| thumbv7m | `--target=thumbv7m-none-eabi -mcpu=cortex-m3 -mfloat-abi=soft` | M3 |
| thumbv7em_soft | `--target=thumbv7em-none-eabi -mcpu=cortex-m4 -mfloat-abi=soft` | Teensy 3.0-3.2 |
| thumbv7em_sp | `--target=thumbv7em-none-eabihf -mcpu=cortex-m4 -mfpu=fpv4-sp-d16 -mfloat-abi=hard -DCOMPILER_RT_ARMHF_TARGET` | STM32F4, Teensy 3.5/3.6 |
| thumbv7em_dp | as above, `-mcpu=cortex-m7 -mfpu=fpv5-d16` | Teensy 4 |
| thumbv8m_soft | `--target=thumbv8m.main-none-eabi -mcpu=cortex-m33+nofp -mfloat-abi=soft` | |
| thumbv8m_sp | `--target=thumbv8m.main-none-eabihf -mcpu=cortex-m33 -mfpu=fpv5-sp-d16 -mfloat-abi=hard -DCOMPILER_RT_ARMHF_TARGET` | RP2350 Arm |
| rv32imc | `--target=riscv32-none-elf -march=rv32imc -mabi=ilp32` | ESP32-C3 |
| rv32imac_zb | `--target=riscv32-none-elf -march=rv32imac_zba_zbb_zbs -mabi=ilp32` | RP2350 Hazard3 |
| rv64imac | `--target=riscv64-none-elf -march=rv64imac -mabi=lp64 -mcmodel=medany` | PolarFire E51 |
| rv64gc | `--target=riscv64-none-elf -march=rv64gc -mabi=lp64d -mcmodel=medany` | U54 |
| xtensa_esp8266 | `--target=xtensa-esp-unknown-elf -mcpu=esp8266 -fintegrated-as` | |
| xtensa_esp32, _esp32s3 | `--target=xtensa-esp-unknown-elf -mcpu=esp32` or `esp32s3`, plus `-Xclang -target-feature -Xclang -windowed` (call0, the ABI the Espressif plan chose) | |

### File sets (full names in `W/keep/lists.json`)

- **Generic, 121 C files**: the `GENERIC_SOURCES` of `CRT/CMakeLists.txt` plus `clear_cache.c`. Drop from our copy what Ada never calls: the complex files (`div?c3`, `mul?c3`), the `*ti*` files on 32-bit targets, `apple_versioning.c`, `os_version_check.c`, `trampoline_setup.c`, the `*hf*` files. With `--gc-sections` they cost no flash, only build time.
- **`fp_mode.c`** is needed by the float files. Take the one in `arm/` or `riscv/` where it exists.
- **thumbv6m**: replace the generic files by `arm/{divsi3,udivsi3,comparesf2}.S` and the patched `addsf3.S`.
- **thumbv7m, 7em, 8m.main**: `arm/{bswapdi2,bswapsi2,clzdi2,clzsi2,comparesf2,divmodsi4,divsi3,modsi3,udivmodsi4,udivsi3,umodsi3}.S`, `arm/fp_mode.c`, and the 20 `arm/sync_fetch_and_*_{4,8}.S`.
- **All Arm**: the 13 `arm/aeabi_*` arithmetic files (`cdcmp cdcmpeq_check_nan cfcmp cfcmpeq_check_nan dcmp div0 drsub fcmp frsub idivmod ldivmod uidivmod uldivmod`) and `arm/aeabi_{memcmp,memcpy,memmove,memset}.S`.
- **RISC-V**: `riscv/{fp_mode.c,save.S,restore.S}`, and `riscv/mulsi3.S` (rv32) or `riscv/muldi3.S` (rv64).
- **Xtensa**: no arch folder in 21.1.8; the generic files are enough.

### What these libraries do not contain (MEASURED)

| Missing | Who supplies it |
|---|---|
| `memcpy memmove memset memcmp` | runtime, section 7 |
| `strlen` | runtime, section 7 |
| `sqrt sqrtf trunc truncf roundf` | Ada runtime maths units. On a target **without** the FPU instruction the unit must use an algorithm: `__builtin_sqrt` there becomes a call to itself (see `plans/sources.md`, item 2) |
| `__atomic_*`, part of `__sync_*` | runtime, section 6 |
| `__aeabi_unwind_cpp_pr0` | Only **Ada** objects refer to it, even with `-fno-unwind-tables`; the C objects of this library do not. Supply an empty body in `light` and `light-tasking`; in `embedded` it comes from the unwinder |

## 4. The RP2040 `addsf3` bug

MEASURED on QEMU `microbit`, op 21 of the test program:

```
0x80487197 - 0x007f9ac1  ->  0x80480c58   compiler-rt 21.1.8, arm/addsf3.S
                             0x80c80c58   correct (x86, and every other target)
```

Both inputs are subnormal; the sum carries into the normal range and the exponent stays 0. The fix in LLVM main (`arm/thumb1/addsf3.S`, main at 339a40007) adds this directly after the significand addition:

```
  // Check for denormal result
  cmp  r2, #0
  bne  1f
  // Add carry bit to exponent
  lsrs r6, r4, #(significandBits + 3)
  adds r2, r2, r6
1:
```

| Option (all MEASURED correct) | Size |
|---|---|
| **Main's `thumb1/addsf3.S`; change its include to `"../assembly.h"`** | 320 bytes |
| Generic `addsf3.c` | 508 bytes |
| Main's `addsf3fast.S` + `fnan2.c fnorm2.c funder.c` | 648 bytes |

Take the first. With the C version all 39 operations also passed with 20,000 inputs each. Main contains more fast Arm float routines; leave them for later. Report nothing upstream: it is fixed there.

## 5. AVR

### 5.1 What LLVM's AVR back end calls (READ `RuntimeLibcalls.td:1499-1541`, `AVRISelLowering.cpp` `LowerDivRem`, `AVRCallingConv.td`; confirmed by the links)

| Group | Names | Convention |
|---|---|---|
| 8/16-bit division | `__{u,}divmodqi4`, `__{u,}divmodhi4` | special: quotient R24 or R23:R22, remainder R25 or R25:R24. Same as libgcc |
| 32-bit division | `__{u,}divmodsi4` | returns quotient and remainder **together** in R18-R25. Same as libgcc. `__divsi3`/`__modsi3` are never called |
| 64-bit | `__muldi3 __{u,}divdi3 __{u,}moddi3` | C |
| Multiplication | `__mulqi3 __mulhi3` (cores without MUL), `__mulsi3` | C |
| Overflow checks | `__mulosi4 __mulodi4` | C |
| Float | `__{add,sub,mul,div}sf3`, `__{eq,ne,lt,le,gt,ge,unord}sf2`, `__fix{uns,}sf{si,di}`, `__float{un,}{si,di}sf` | C |
| Start-up | `__do_copy_data`, `__do_clear_bss` | only a reference, whenever `.data`/`.bss` exist: **the start-up code must define both symbols** |

Shifts, clz, ctz and popcount are inline.

**Why compiler-rt alone is wrong.** Its `__udivmodsi4(a, b, *rem)` has another prototype than the libcall of the same name. On avr5, 32- and 64-bit division and 64-bit float conversion returned wrong values and overflow-checked multiplication crashed (MEASURED: ops 7, 8, 11, 28 wrong, 14 crashed). Nothing warns at link time. Therefore **never put `udivmodsi4.c`, `divmodsi4.c`, `divsi3.c`, `modsi3.c`, `udivsi3.c`, `umodsi3.c` into an AVR library**.

### 5.2 Families

207 devices named ATmega* or ATtiny* in GCC 16.1's device-specs (MEASURED against the bundled clang; where clang knows the device, the family agrees every time).

| Family | Devices | |
|---|---|---|
| avr1 | ATtiny11, 12, 15, 28 | **Impossible**: no RAM, no C ABI; clang rejects them. Say so in the documentation |
| avr2 (8-bit SP) | ATtiny22, 26 | |
| avr25 (8-bit SP) | ATtiny13/a, 24/a, 25, 261/a, 2313/a | |
| avr25 | 18: ATtiny43u, 44, 45, 48, 84, 85, 87, 88, 441, 461, 828, 841, 861, 4313 and variants | |
| avr31 | ATmega103 | |
| avr35 | ATmega8u2, 16u2, 32u2, ATtiny167, 1634 | |
| avr4 | 15: ATmega8, 48, 88, 8515, 8535 and variants | |
| avr5 | 85: ATmega16 to 64 classes, among them 168, 328P, 32U4, 644 | |
| avr51 | 9: ATmega128, 1280, 1281, 1284 and variants | |
| avr6 | ATmega2560, 2561, 256rfr2, 2564rfr2 | |
| avrxmega3 | 47: megaAVR 0-series, tinyAVR 0/1/2-series | |
| avrtiny | ATtiny4, 5, 9, 10, 20, 40, 102, 104 | section 5.6 |

Eight existing devices are unknown to clang 21.1.8: **ATtiny3214, 416auto, 424, 426, 427, 824, 826, 827**. Compile them with `-mmcu=avrxmega3` (Ada: `-mcpu=avrxmega3`) or add them to `AVRDevices.td` in our LLVM. avrxmega2 and 4 to 7 were built and tested too, but no ATmega or ATtiny uses them; avr3 is needed only for older AT parts.

One library per family is enough, except for the **8-bit stack pointer**: these eleven parts have no SPH register, and `__muldi3` uses `_prologue`/`_epilogue`, which touch it. Build variants `avr2_sp8` and `avr25_sp8` with `-mmcu=attiny26` and `-mmcu=attiny25` and the headers `W/keep/mac/avr2_sp8.h` and `avr25_sp8.h`, which leave out `__AVR_HAVE_SPH__` and `__AVR_HAVE_16BIT_SP__`. MEASURED for both: all functions assemble, `_prologue` accesses SPL only, and 13 operations, among them 64-bit multiply and divide, gave the same results as the normal variant.

### 5.3 Integer part: GCC 16.1 `lib1funcs.S`

Three things stop clang (MEASURED on all 16 families):

1. `.func`/`.endfunc` are unknown -> `-include noop_func.inc` (empty macros).
2. Constants like `lo8(-3)` do not parse for negative numbers, and one label is defined twice -> `W/keep/lib1funcs.patch`.
3. Missing predefined macros -> `-include macros/<family>.h`.

With all three: 149 of 153 functions on 15 families, 63 of 66 on avrtiny. What remains is not needed: four fixed-point rounding functions, and on avrtiny `_tablejump2` (LLVM emits no jump tables there) and two start-up functions, which our start-up code replaces.

**The macros, and why they matter.** clang does not define `__AVR_HAVE_SPH__`, `__AVR_HAVE_16BIT_SP__`, `__AVR_HAVE_ADIW__`, `__AVR_SFR_OFFSET__`, `__AVR_ENHANCED__`, `__AVR_MEGA__`, `__AVR_XMEGA__`, `__AVR_HAVE_RAMP{D,X,Y,Z}__`, `__AVR_ERRATA_SKIP__`, `__AVR_ERRATA_SKIP_JMP_CALL__`, `__AVR_PM_BASE_ADDRESS__`, `__AVR_TINY_PM_BASE_ADDRESS__`. It wrongly defines `__AVR_HAVE_ELPM(X)__` for avrxmega2 and `__AVR_2_BYTE_PC__` for avrxmega7. The files compile without them and are wrong. **Our own start-up assembler needs the same headers** wherever it tests such a macro.

With them, I linked each object alone and compared bytes with the GNU as version: 2142 of 2298 are the same. The rest are functions we do not use: `_powif` (15, other configuration), `_ctors` and `_copy_data` (19, start-up code), and fixed-point rounding (122, not comparable).

The headers for avr31, avr51 and avr6 also define `RAMPZ_IO_ADDR 0x3B`, see 5.4.

**One object per function.** `lib1funcs.S` is meant to be assembled once per function with `-DL<name>`; gprbuild compiles a source once. So generate wrappers (MEASURED to work):

```
/* avr/int/mulsi3.S */
#define L_mulsi3 1
#include "../lib1funcs.S"
```

Functions a link really pulled in over all tests (MEASURED), so the first list to generate:

```
all:             _mulsi3 _udivmodqi4 _divmodqi4(1) _udivmodhi4 _divmodhi4 _udivmodsi4 _divmodsi4 _negsi2
not avrtiny:     _muldi3 _udivdi3 _divdi3 _udivmod64 _negdi2 _prologue _epilogue
without MUL (avr2 avr25 avr3 avr31 avr35 avrtiny):  _mulqi3 _mulhi3
with MUL:        _muldi3_6 _muluhisi3 _umulhisi3 _mulhisi3(1)
```

(1) not seen in the tests, belongs to the same group. On avrtiny leave out `_udivmodsi4` and `_divmodsi4` (5.6).

Switches: `clang --target=avr -mmcu=<family> -include macros/<family>.h -include noop_func.inc -c`.

### 5.4 `Float`: avr-libc 2.3.2 `fplib`

- 73 of 81 files assemble unmodified; `W/keep/fplib.patch` repairs the other eight, which have the same negative-constant problem.
- Linked and compared with GNU as, 1288 of 1295 objects are byte-identical. The other seven are `fp_powser` on families with more than 64 KB of flash; they did not link:
- **`fp_powser.S` leaves `RAMPZ_IO_ADDR` undefined** on avr31, avr51 and avr6 (GNU as too), because avr-libc takes it from a device header. `sin cos exp log` and others need it. Fixed by `#define RAMPZ_IO_ADDR 0x3B` in those three headers, already in `W/keep/mac`. avrxmega4 to 7 need the same if they are ever added.
- **Coefficient tables are in sections `.progmemx.*`.** Linker scripts must place `*(.progmem* .progmemx*)` in flash, and `KEEP` is not needed.
- Extra switches: `-nostdinc -Iavr/inc -I<avr-libc>/include -I<avr-libc>/common -I<avr-libc>/libm/fplib`; `inc/config.h` may be empty.
- Arithmetic needs: `addsf3 addsf3x cmpsf2 gesf2 unordsf2 divsf3 divsf3x mulsf3 mulsf3x fixsfsi fixunssfsi fixsfdi floatsisf floatdisf floatundisf fp_cmp fp_inf fp_nan fp_pscA fp_pscB fp_round fp_split3 fp_zero`, plus `fp32def.h asmdef.h`. Add `sqrt sin cos ...` with the maths units: LLVM calls them as `sin`, `cos` with 32-bit arguments.

Maths functions, MEASURED against x86 double precision with 100 arguments each on avr25, avr5, avr51, avr6, avrxmega3 (the same result on all five), largest error in units of the last place:

| 0-1 | 2 | 3-4 | 19 |
|---|---|---|---|
| sqrt (0), sin, atan, log, log2, atan2, hypot, cbrt | cos, log10, asin, acos, tanh | tan, exp, sinh, cosh | pow (relative error 1e-6) |

**Known deviation:** division truncates instead of rounding when the *result* is subnormal. MEASURED with 20,000 random pairs: 82 results differ, all subnormal, all exactly 1 unit too small in magnitude. Every other float operation matched for all 20,000. Accept and document it. Correct at any price would be compiler-rt's `divsf3.c`: 3050 against 1246 bytes for the test image, 2155 against 777 cycles.

### 5.5 `Long_Long_Float` (64 bit)

GNAT-LLVM on AVR: `Long_Float` is 32 bits, `Long_Long_Float` 64 bits, `Integer` 16, `Long_Long_Integer` 64 (MEASURED).

Take from compiler-rt, compiled with **`-mdouble=64`** (without it, clang compiles these files as 32-bit without a message):

```
adddf3 subdf3 muldf3 divdf3 negdf2 comparedf2 fixdfsi fixdfdi fixunsdfsi fixunsdfdi
floatsidf floatdidf floatunsidf floatundidf extendsfdf2 truncdfsf2 powidf2  + fp_mode
```

Also `mulosi4.c` and `mulodi4.c` for overflow checks. **These are all the compiler-rt files AVR needs.** Add `abort`, which `int_util.c` would call, or leave that file out.

MEASURED: all ten 64-bit float operations pass on avr5, avr6, avrxmega3. On avr25 two test images exceeded 8 KB. Sizes: add about 4 KB, multiply 3.4 KB, divide 4.2 KB.

Alternative: GCC's `libf7`. Its 60 assembler modules assemble with clang on avr25, avr5, avr6 and avrxmega3 (MEASURED); its C part (`libf7.c`) was not compiled, and nothing of it was run. Consider it only if flash size of 64-bit floats becomes a complaint.

### 5.6 avrtiny

- 32-bit division from libgcc is **wrong** there: LLVM returns the 8-byte result through a hidden pointer and passes the second operand on the stack. Use `W/keep/tiny_divmod.c` (MEASURED: ops 7, 8 and 14 pass with it).
- Passing (MEASURED): all 8-, 16-, 32-bit arithmetic, 64-bit multiplication, shifts, overflow checks, and single float operations as test images of 4 to 8 KB.
- The real chips have 512 bytes to 4 KB of flash. Float addition alone is 4.1 KB, 64-bit division 11 KB. **Document: no `Float`, no 64-bit division.** `fplib` is empty on avrtiny, so do not link compiler-rt's float: an unresolved symbol is the better message.

### 5.7 Linker

- **`ld.lld` does not check the range of `rcall`/`rjmp`** (`R_AVR_13_PCREL`). Images over 8 KB on families without `call` jump to a wrong address, without a message (MEASURED). So each AVR linker script must have `MEMORY` with the real flash size. For parts with 8 KB or less the wrap-around is correct, because the hardware wraps too. Also worth a patch in our lld.
- Archive order: `int` + `fplib` first, then the compiler-rt part.

### 5.8 Compiler findings on AVR

- `llvm-gcc -mmcu=X` is taken as a feature name and ignored apart from a message; use **`-mcpu=X`**. clang needs `-mmcu=X`.
- `-O0` stops with "ran out of registers during register allocation" on an assignment of an unconstrained array slice. Compile AVR runtimes with `-Os`, and warn users about `-O0`.

## 6. Atomics

MEASURED with `pragma Atomic` in Ada, 1/2/4 bytes:

| Target | Switch for llvm-gcc | Load and store | Read-modify-write the runtime must supply |
|---|---|---|---|
| thumbv6m | **`-matomics-32`** | inline with `dmb` | `__sync_*` of 1, 2, 4 bytes |
| rv32imc | **`-mforced-atomics`** | inline with fences | `__sync_*` |
| thumbv7m/7em/8m, rv32imac, rv64, ESP32, S3 | none | inline | none up to 4 bytes (rv64: 8) |
| ESP8266 | `-mforced-atomics` | inline | **the compiler stops**: `Cannot select: AtomicCmpSwap` |
| AVR | none | 1 and 2 bytes inline; 4 bytes call `__sync_val_compare_and_swap_4` and `__sync_lock_test_and_set_4` | those, and `__sync_fetch_and_*` from C |

- Without the switches, v6m and rv32imc call `__atomic_load_4` and so on for each `Atomic` object. `-mattr=+x` is not understood, the form is `-mx`. clang does not know `-matomics-32`; there it is `-Xclang -target-feature -Xclang +atomics-32`.
- `-march=rv32imc` in llvm-gcc does not reach the object's attribute section (it said `rv32i2p1`); check that `m` and `c` are really used, or write `-mm -mc`.
- 8-byte atomics call `__atomic_*_8` on every 32-bit target. `Support_Atomic_Primitives` must not claim them.
- **ESP8266:** cause READ in `XtensaISelLowering.cpp:363-370`: 32-bit atomics are declared supported although `S32C1I` is missing. Fix in our port as RISC-V does: expand to `__sync_*` libcalls. Until then keep C code with RMW atomics out.

Implementation, in Ada, in the core crates and **not** in this crate, because it depends on the number of cores: unit `System.BB.Atomics`, exporting `__sync_val_compare_and_swap_{1,2,4}`, `__sync_lock_test_and_set_{1,2,4}`, `__sync_fetch_and_{add,sub,and,or,xor,nand}_{1,2,4}`.

- Single core: save the interrupt state, disable, operate, restore. AVR: save SREG, `cli`, operate, write SREG.
- RP2040 with two cores: additionally SIO spinlock 31, and write only if the value changes (see `plans/rp2.md`, section on the SMP lock).
- Do not use compiler-rt's `atomic.c`: it takes spin locks itself and can hang between an interrupt and a task on one core (READ/INFERRED).

SPARK: put the pure function (old value, operand -> new value) into a SPARK unit and prove it; the wrapper with the machine code stays `SPARK_Mode => Off`.

## 7. memcpy, memmove, memset, memcmp, strlen

**The compiler always needs the first four**, also with `-fno-builtin`: array and record assignments, aggregates and comparisons call them (MEASURED).

**Recursion test.** bb-runtimes' Ada bodies (`s-memcop s-memmov s-memset s-memcom`) compiled with GNAT-LLVM: thumbv6m at `-O0 -O1 -O2 -O3 -Os`, thumbv7em and rv32imc at `-O2`, each with and without `-fno-builtin`. **No body called itself.** Reason (READ `LoopIdiomRecognize`): LLVM leaves functions named `memset` and `memcpy` alone. It does not exempt `memmove` and `memcmp`, so this is luck, not a guarantee.

What does happen: an ordinary Ada fill loop becomes `memset` or `__aeabi_memclr` at `-O2` and `-Os`. C bodies recurse as soon as they carry another name.

Decision:

| Target | Provider |
|---|---|
| Arm, RISC-V, Xtensa | The Ada bodies, in the **runtime**, compiled with `-O2 -fno-builtin`, never with LTO. Good candidates for SPARK contracts |
| AVR | avr-libc `string/{memcpy,memmove,memset,memcmp,strlen}.S`, in **this crate** (`memcpy` 18 bytes, `memmove` 36 on avr5). Then the AVR runtimes must not contain the Ada bodies |

- `strlen`: `Interfaces.C.Strings` uses it and LLVM can create calls. Add an Ada body for the others.
- **CI check:** disassemble the four bodies and fail if one contains a relocation to `mem*` or `__aeabi_mem*`.
- `-fno-builtin` replaces `-fno-tree-loop-distribute-patterns` from RTS.md and RTS-GUIDE.md. The compiler implements it as attribute `no-builtins` (READ `gnatllvm-codegen.adb:414`). Applications do not need it, since the four functions exist.
- ESP8266: IRAM and mapped flash allow only 32-bit accesses. A byte-wise `memcpy` from there traps (READ in Espressif documentation, not tested). Either keep constants in RAM or handle the exception; decide in the Espressif crate.

## 8. Test route

**Program:** `tests/vec.c`. `-DOP=n` selects one of 39 operations (0-28 integer and 32-bit float, 30-39 64-bit float), `-DN=` the number of pseudo-random inputs with many corner cases. It prints one hash. `ref.txt` holds the x86 reference for N=300; build the reference with **clang**, because the argument evaluation order matters.

| Target | Simulator | Result (MEASURED) |
|---|---|---|
| thumbv6m | QEMU `microbit`, semihosting | 38 of 39; subtract wrong, fixed by section 4 |
| thumbv7m, 7em soft/sp/dp, 8m soft/sp | QEMU `mps2-an385 -an386 -an500 -an505` | 39 of 39 each |
| rv32imc, rv32imac+Zb, rv64 lp64, lp64d | QEMU `virt` | 39 of 39 each |
| ESP32, ESP32-S3 (windowed **and** call0), ESP8266 | Espressif QEMU `-M sim -cpu esp32`, `esp32s3`, `lx106`, `-semihosting -serial stdio` | 39 of 39 each |
| AVR, 15 families without avrtiny | avrtest | 28 of 29 (division, section 5.4) |
| avrtiny | avrtest-tiny | section 5.6 |

Notes for CI:

- avrtest: github.com/sprintersb/atest, GPL, build in CI, do not copy it into the repository. `avr0.S` includes its `avrtest.h`. Run with `-d`, or `.data` is not loaded.
- Xtensa was tested with **Espressif's** clang esp-21.1.3_20260408. The port into 21.1.8 comes from the same sources, but its build had not finished; repeat with it (`run_x0.py`).
- Xtensa literals must lie before the code that uses them: place `*(.literal .literal.*)` before `.text` in every script.
- Four checks per AVR variant: symbols defined twice, undefined symbols, instruction comparison with a stored reference, image size.
- Suggested CI: N=300 on every push for all variants (minutes), N=20000 before a release.
- **Board image:** the same program with its output in the console FIFO, comparing against constants. RP2040 and one AVR part are the most useful, since they use the most library code.

## 9. Order of work

1. Copy `W/keep/` (`m.c` is the maths test, `cmpbytes2.py` the byte comparison). Import compiler-rt files, licences, `UPSTREAM.md`.
2. Arm and RISC-V variants, with the `addsf3` fix. Run `run_q.py`.
3. `System.BB.Atomics` in the core crates; `-matomics-32` and `-mforced-atomics` in their projects.
4. AVR: headers, patches, generated wrappers, avr5 first. Compare the results with `run_avr.py gcc avr5`.
5. AVR: the remaining families; the two 8-bit-SP variants (run with `__stack=0xff`).
6. avrtiny.
7. Xtensa, when the compiler port is built.
8. CI job.

## 10. Improvements for the compiler repository (optional)

1. AVR assembler: accept `lo8(-3)`. Then both patches shrink to one duplicate label.
2. lld: range check for `R_AVR_13_PCREL`, except for flash of 8 KB or less.
3. clang: define the missing AVR macros. Then the headers go away.
4. ESP8266 atomics (section 6). This one blocks RMW atomics.
5. Add the eight unknown ATtiny parts.

## 11. Sources

| What | Where | Commit | Licence |
|---|---|---|---|
| compiler-rt 21.1.8 | `CRT` (local tree HEAD 8c928b53c; compiler-rt unchanged from 21.1.8) | 2078da43e | Apache-2.0 WITH LLVM-exception |
| `arm/thumb1/addsf3.S` | github.com/llvm/llvm-project, main | 339a40007ac7dbe020fda83d47cda38aa576b061 | same |
| `lib1funcs.S`, `lib1funcs-fixed.S` (they include nothing else) | `LIBGCC`, GCC 16.1.0 | 6afcc4f | GPL-3.0-or-later WITH GCC-exception-3.1 |
| `fplib`, `string`, headers | github.com/avrdudes/avr-libc, tag avr-libc-2_3_2-release | 490384175ced9b387a1c76d86f6ee7f0cff70109 | modified BSD |
| Ada `s-mem*` bodies | bb-runtimes / GNAT 16.1 | ba6bcc9788958ef358bb0caa734966e113ddebc8 | GPL-3.0-or-later WITH GCC-exception-3.1 |
| avrtest (tool only) | github.com/sprintersb/atest | cc096101c11c3ca2c941d24f419123af1447d704 | GPL |
| Espressif clang (tool only) | github.com/espressif/llvm-project, release esp-21.1.3_20260408 | archive sha256 6e62bf1973b57b5388aad281ce1463e953e70b3d8df74ef4668c70f31fbeda63 | Apache-2.0 WITH LLVM-exception |

## 12. Not tested

- Any board.
- `libf7` beyond assembling its 60 modules.
- Behaviour with LTO.
- Ada `mem*` bodies on Xtensa: there was no GNAT with that back end yet.
- The crate and its project file as such: everything was built by scripts, not by gprbuild.
