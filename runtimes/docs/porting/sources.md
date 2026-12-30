# Tier 1: the shared source snapshot

For the engineer who writes `runtimes/`. Labels: **MEASURED** = I ran it here; **READ** = I read it in the source or commit; **INFERRED** = my conclusion, not run.
No board and no emulator was used. Nothing was linked. "Compiles" below means only that.

## 0. Result in short

* Rule for the origin of each unit: **GCC 16.1.0 for every unit GCC has in the variant we need; the snapshot in alire-project/bb-runtimes `d7ab8df` for the "hie" variants, which GCC does not have; AdaCore/bb-runtimes `master` 854b50e for architecture and board files**, not the restructuring branch, which is older on RISC-V.
* The split needs very few overlays: 998 of 1069 files are in the two `common` directories, 71 are in 22 small directories. No basename occurs twice in any profile.
* The tree, the table and the unit lists exist, ready to copy: `<work>/plans/sources/` (section 3).
* MEASURED: with this tree plus the FSF target files, GNAT-LLVM compiles the Ada units of six sets (seven target configurations). The only real errors are in the two semihosting-bound ARM files, which we replace anyway (section 5).
* The snapshot is tied to GNAT 16.1.0. GCC 16.2.0 exists, but several of its run-time units need the 16.2 front end (section 4.3).

## 1. Upstreams

| What | Repository | Commit | Date |
|---|---|---|---|
| GCC 16.1.0 (base) | gcc-mirror/gcc; local `<build>/gcc161` | 6afcc4f6da931eb93f3ab001a0dd9650ea71d1ea | tag |
| GCC 16.2.0 | same | 78d4ac73dd391005b895a6148cd9831e28e1208b | 2026-08-07 |
| releases/gcc-16 head (backports) | same | 5b20e84da8481892231706e9a002f3a1fd06e9d4 | 2026-12-28 |
| hie units | alire-project/bb-runtimes, `gnat-fsf-16` = tag v16.1.0-1 | d7ab8dfeb959aa572f649c7e9835a5d940994cbb | |
| its AdaCore base | AdaCore/bb-runtimes | 52a37f742573aec22a988bd9b13f0e49c155d829 | 2025-12-16 |
| target files | AdaCore/bb-runtimes `master` | 854b50ec30e7abb1874e56e0a1c5b32b76d40137 | 2026-12-16 |
| restructuring | `release/bb-runtimes-restructuring` | ba6bcc9788958ef358bb0caa734966e113ddebc8 | 2026-12-10 |
| | `release/27.1` / `27.0` | 6316403 / 314e110 | forked 2026-09-08 |
| compiler patches | Ada-Machine-Org/gnat-llvm `ovenpasta-master` (16.1.7) | 3813e423 | |

READ, ancestry checked with git: the restructuring branch left `master` at 19bd1c66 (2026-04-28). Fixes made on master after that are missing there. `release/27.x` adds only 5f26fe48 (Cortex-A/R FPU split) and CI; `alire/master` adds nothing. The user named the restructuring branch: everything we take from it is also on master, in other paths. The snapshot's own generator ran on AdaCore's internal GNAT commit 22cc6159, which is not public.

## 2. What FSF 16.1 ships (MEASURED, comparison without "Copyright" lines)

Snapshot of 1200 files: 74 byte-identical to GCC 16.1.0, 877 differ only in the copyright line, 134 have the same name and other content, 116 (one is JSON) are not in GCC. The last two groups are hie variants except eight files:

| File | Difference to GCC 16.1.0 | Take |
|---|---|---|
| `g-comver.adb` | `Ver_Len_Max` 64, GCC has 256 | GCC |
| `g-heasor.adb`, `g-hesora.adb/.ads`, `g-hesorg.adb` | without the heap sort overflow fix ca0589a9d | GCC |
| `s-stposu.adb/.ads` | dangling reference to `Curr_Ptr`; no `_Adjust_Clone` (7dc00168e) | GCC |
| `g-htable.ads` | comments | GCC |

`cert/unwind-sjlj-cert.c` is not in GCC and not needed.

Units per FSF runtime, `gnat` directory (identical / copyright only / hie variant / not in GCC / from bb-runtimes):
light-cortex-m0p 15/288/28/33/6; light-rv32imac 15/288/28/30/3; light-rv64imafdc 15/420/28/30/3; light-tasking-rpi-pico 15/288/29/33/20 and 3 from templates; embedded-rpi-pico 69/677/35/28/20 and 3; embedded-polarfiresoc 70/811/35/26/8.
Of the `gnarl` files, 13 to 17 per runtime come from GCC, all others are hie or bb-runtimes.

light is a subset of light-tasking. In light-tasking but not in embedded: `s-libc s-liinfi s-memcom s-memcop s-memmov s-memset s-memtyp s-restri s-rident s-sssita` (FSF embedded uses newlib instead).

## 3. Proposed directories

`runtimes/rts_sources/machine/` (console) already exists in the checkout. Next to it:

```
runtimes/rts_sources/
  gnat/common                 919   no variants
  gnat/light                   14   light and light-tasking
       a-chahan a-elchha a-except a-strsup a-tags i-c (.ads/.adb) s-assert.adb s-memory.ads
  gnat/embedded                15   the same units and s-memory.adb
  gnat/light_only               1   s-memory.adb, plain bump allocator
  gnat/light_tasking_only       1   s-memory.adb, compare-and-swap
  gnat/word32, word64           5   a-decima.ads i-cexten.ads s-atopri.ads s-scaval.ads/.adb
  gnat/param32_light param32 param64_light param64   1   s-parame.ads
  gnat/no_fma, fma              1   s-dorepr.adb   (FSF takes fma for rv64gc and rv32gc only)
  gnat/sqrt_softsp hardsp       1   s-lisisq.adb
  gnat/sqrt_softdp harddp       1   s-lidosq.adb
  gnat/zcx_arm, zcx_dwarf       3   s-excmac.ads/.adb s-traceb.adb   (embedded only)
  gnarl/common                 79
  gnarl/light_tasking, embedded 5   s-taskin.ads s-tpobop.* s-tposen.*
  gnarl/timer32, timer64        2   s-bbbosu.ads s-bbtime.adb
  lists/                            the six .lst files
  provenance.csv
```

Architecture and board files belong in tier 3 (`rts_support_*`), see section 6.

`Source_Dirs` per configuration (each line: one from each group; word size and FPU are properties of the chip):

| | light | light-tasking | embedded |
|---|---|---|---|
| always | gnat/common, light, light_only | gnat/common, light, light_tasking_only, gnarl/common, gnarl/light_tasking | gnat/common, embedded, gnarl/common, gnarl/embedded |
| word | word32 or 64 | same | same |
| param | param32_light or param64_light | param32 or param64 | param32 or param64 |
| timer | none | timer32 (ARM) or timer64 (RISC-V) | same |
| unwinder | none | none | zcx_arm or zcx_dwarf |
| sqrt | see below | | |

| FPU | chips | sqrt single | sqrt double | dorepr |
|---|---|---|---|---|
| none | RP2040, M3, ESP32-C3 | softsp | softdp | no_fma |
| single only | STM32F4, **RP2350 M33**, Teensy 3.5/3.6 | hardsp | **softdp** | no_fma |
| single and double | Teensy 4 (M7), U54 | hardsp | harddp | U54 fma, M7 no_fma |

The directories are disjoint by construction, so the order does not matter and trap "silent shadowing" of RTS-GUIDE section 11.1 cannot occur inside tier 1. Keep it so: the CI check (section 7) must fail on a basename that occurs twice in the directories of one leaf.

**Membership.** One `Source_List_File` per profile and word size, from `<work>/plans/sources/`: `light32.lst` 363, `light64.lst` 495, `light_tasking32.lst` 441, `light_tasking64.lst` 573, `embedded32.lst` 881, `embedded64.lst` 1015. A leaf's list is this list plus its tier-3 names plus the console. The 64-bit sets add packs 65 to 127, 128-bit arithmetic and the `*_lll_*` units.

**Left out on purpose:** CHERI, cert, Leon, PowerPC, x86, `semihosting/` and `s-semiho` (console is a FIFO; `gnat/common/a-textio.adb` is the `system_io` version, calling `System.Text_IO`), `ctors_dtors`, `newlib-bb.c`, `unwind-dw2-fde*`, `tconfig.h`, `tsystem.h`, and the C++ units `g-cpp g-cppexc g-cppstd g-cstyin` (MEASURED: GNAT-LLVM says "Convention C++ not supported").

### Provenance table

`provenance.csv`, one row per file: `path, class, origin, commit, upstream_path, git_blob, sha256, licence, note, used_by`.
`class` is `verbatim` (1064 files), `backport` (4), `patched` (1: `raise-gcc.c`). Origins: GCC 911, alire-project/bb-runtimes 158. Licences found in the headers: GPL-3.0-or-later WITH GCC-exception-3.1 for 996, the "derived from the Ada Reference Manual, freely copy and modify" notice for 73.
Add in the repository a `test` column, required for `backport` and `patched` (issue 42), and `own` as a fourth class. Do not edit SPDX lines into verbatim files: it would break the hash. The table carries the licence; own files get the SPDX line (issue 18). Add COPYING3 and COPYING.RUNTIME.
`target-provenance.csv` does the same for 102 target files: path, blob on master, and whether master and restructuring differ from what FSF 16.1 shipped.

The scripts used are in `scripts/`; `tree.py` rebuilds tree, table and lists from the clones in `<work>/research/sources/`.

## 4. Fixes

### 4.1 From AdaCore/bb-runtimes, to take

| Commit | What | Where present |
|---|---|---|
| 86367b9e | RISC-V context switch restored fs0..fs11 from `t0` instead of `a1`. FSF 16.1 ships the bug; same as our 6e7e4f3 | master, restructuring |
| 119fb473 | PolarFire PLIC: threshold/claim block is context `2*hart-1`, enable block is per hart | **master, 27.x only** |
| 5ef49d15 | GOT inside `.data`; else it lands after `_end`, on the heap | **master, 27.x only** |
| 9fc719d6 | `__stack_size` honoured for each hart | **master, 27.x only** |
| de44d5a4 | one PolarFire runtime, always SMP | **master, 27.x only** |
| af034b2d | riscv64 for GNAT-LLVM: `-mcmodel=medany`, `.section .start,"ax"`, `__eh_frame_hdr_start/_end` and `__eh_frame_start/_end` for libunwind, no `__libc_init_array` under `__clang__` (issue 38) | master, 27.x only |
| c129f11d d6077a17 ca3d9ec3 22b4d926 6c872acc 7826c734 | U54 SMP: start-up, IPI over CLINT MSIP, timers, trap handler per hart | both |
| d16a367f | `Hart_Id_Range` on single-hart boards; the shared CLINT code needs it | master, 27.x only |
| 7c5b775c | `Support_Atomic_Primitives` in every `system.ads` (False on ARM/armv6m) | **master only** |
| e408eb5e | `No_Protected_Types` (light) and `No_Streams` (light, light-tasking) in `system.ads` | both |
| 0a080c5a d3779d7d | LLVM switches: `-fno-builtin` for `-fno-tree-loop-distribute-patterns`, no `-fcallgraph-info`, `-nostartfiles`; embedded links `-Wl,--eh-frame-hdr -lgnarl -lgnat -lc -lunwind` | both |
| bc1a1012 | `System.Elaboration_Allocators` in every runtime. The GNAT 16.1 front end and binder call it for `No_Standard_Allocators_After_Elaboration`; FSF 16.1 forgot the unit. Added to the tree from GCC 16.1.0 | both |
| ad4cdf2f | PLLQ parameter for STM32 | master, 27.x only |

Note on af034b2d: take the files from master, not the commit, since later commits changed the same files.

### 4.2 From GCC releases/gcc-16, to take (already in the tree, class `backport`)

| File | Commit | What |
|---|---|---|
| `s-genbig.adb` | d89f56a2 | wrong sign in big-number exponentiation |
| `s-fatgen.adb` | c35d4097 | `'Valid` of floats |
| `s-carsi8.adb`, `s-carun8.adb` | f02e04cd (these two only) | address conversions without aliasing violation; relevant because LLVM uses TBAA |

MEASURED: all four compile with the 16.1 front end. Each still needs its test.

### 4.3 Do not take

* From gcc-16 head or 16.2: `s-bitops` (c616347b), `s-casi16/32/64/128` and `s-caun16/32/64/128` (rest of f02e04cd), `SS_Allocate_Any_Controlled` in `s-stposu` (0be9c1d0). The compiler calls these with a profile that changed together with the front end. From GCC master nothing.
* `9bc37db5` (`System.Interrupt_Types`, source not public), `d5ef86c6` (needs a newer GNAT), `a4e347ff`/`5f26fe48` (Cortex-A/R), `35616074`/`f1654d1a`, `b11dc4f6`/`14cb3067` (reverted).
* Board clocks of `nucleo_f401re`: 168 MHz, while the F401 limit is 84 MHz; the template comment allows F411 200 MHz, limit 100 MHz (limits from memory: check against the data sheets; see `stm32f4.md`).

### 4.4 Defects that no upstream has fixed

1. **PLIC initialisation (issue 37), READ.** `s-bbripl__polarfiresoc.adb`, `Initialize`, still assigns aggregates to `Hart_0_M_Mode_Enables` and `Harts_Enables`. Also `with Size` covers S-mode words. Replace with a loop that writes 32-bit words one by one.
2. **`sqrt` calls itself, MEASURED by disassembly.** `math/harddp/s-lidosq.adb` implements `sqrt` with `__builtin_sqrt`, `math/hardsp/s-lisisq.adb` does the same for `sqrtf`. Without the matching FPU instruction this is a call to itself, an endless recursion. FSF 16.1 ships it in `light-cortex-m33f` (`sqrt`: `b.w sqrt`) and `light-cortex-m23` (`sqrt` and `sqrtf`: `bl` to itself, so the stack overflows). GNAT-LLVM compiles the M33 file to the same code. The RP2350 must therefore use `sqrt_softdp`. CI check: disassemble `sqrt` and `sqrtf` and fail on a relocation to the own name.
3. **RP2040 SMP atomics, READ/INFERRED.** `s-bbarat` implements `__sync_lock_test_and_set_1` and `__sync_bool_compare_and_swap_4` by masking interrupts of the calling core. FSF uses it unchanged in `*-rpi-pico-smp`, where `s-musplo` uses it as lock between the cores: both cores can take the lock. Use a SIO hardware spinlock (SPINLOCK0..31 at 0xD0000100 + 4n; interrupts masked while held).
4. **rv32 `s-atopri.ads`, MEASURED.** FSF gives rv32 the 64-bit version, which leaves `__atomic_load_8` and `__atomic_compare_exchange_8` undefined. The tree uses `word32` for rv32.
5. `s-memory` in light-tasking needs compare-and-swap: on armv6m and on ESP32-C3 (no A extension) that is a library call.

### 4.5 Patches of gnat-llvm

* `gcc-16-wasm-eh-raise-gcc.patch`, then `gcc-16-arm-clang-raise-gcc.patch` change `raise-gcc.c`; needed for ARM EHABI with Clang. MEASURED: both apply in this order; already applied in the tree.
* Compiler side, no source change: `configurable-rts-library-finalization` (binder), `allow-reraise-no-propagation`, `repinfo-accessors`.
* `foreign-thread-tasks` (`s-tassta`, `s-tporft`) and all `android-*` patches concern units we do not have.
* `llvm-interface/SEPARATE-RUNTIMES.md`: a runtime root may contain `target.atp`, `ada_source_path`, `ada_object_path`.

## 5. Compile test with GNAT-LLVM (MEASURED)

`<build>/tc/llvm/bin/llvm-gcc -c --RTS=<dir> -gnatg -gnatp -gnatn2 -nostdinc -O2 -ffunction-sections -fdata-sections -fno-builtin`, one file at a time, Ada files only. Tier-1 tree plus target files of the FSF runtime whose names are not in our list.

| Set | Target switches | compiled | real errors |
|---|---|---|---|
| light32 | `thumbv6m-none-eabi -mcpu=cortex-m0plus` | 223 | `s-sgshca`, `s-textio` |
| light32 | `riscv32-unknown-elf -march=rv32imc -mabi=ilp32` | 223 | none |
| light64 | `riscv64-unknown-elf -march=rv64gc -mabi=lp64d -mcmodel=medany` | 296 | none |
| light_tasking32 | `thumbv7em-none-eabihf -mcpu=cortex-m4` | 280 | `s-sgshca`, `s-textio` |
| light_tasking64 | as light64 | 345 | none |
| embedded32 | as light_tasking32 | 523 | `s-sgshca`, `s-textio` |
| embedded64 | as light64 | 590 | none |

`s-sgshca__cortexm.adb` and the FSF `s-textio.adb` use semihosting; both must be replaced by our versions.
Separate bodies cannot be compiled alone ("cannot generate code for file ... (subunit)"): `g-io-put s-dorepr s-liinfi s-bbsumu s-bbsuti a-calclo a-excach a-exexda a-exexpr a-exextr a-exstat`. That is normal; gprbuild knows it.
Not tested: C and assembly files, linking, `-gnata`, any execution, armv6m and rv32 with tasking from this tree (the FSF pico-smp sources compile for armv6m apart from subunits and semihosting), Xtensa.

AVR (`avr-unknown-unknown -mmcu=atmega328p`, `system-xi-avr.ads`, light32 FSF sources): 219 compile. `interfac.ads`, `s-valflt`, `s-lidosq` fail on warnings, because `Long_Float` has 32 bits there. AVR needs its own overlay: `interfac.ads` without IEEE_Float_64, no double mathematics, and its own shorter list.

**What the library must supply** (full lists: `undefined-*.txt`):

* light, no FPU: `__aeabi_*` soft float, 64-bit division, `__aeabi_mem*`, `__aeabi_unwind_cpp_pr0/1` (empty bodies are enough without unwinding). rv32imc: `__adddf3 ... __umoddi3`.
* rv64: only `__divti3 __udivti3 __umodti3`.
* armv6m and rv32imc: `__atomic_load_1/2/4 __atomic_store_1/4 __atomic_exchange_1 __atomic_fetch_add_4 __atomic_fetch_sub_4 __atomic_compare_exchange_1/2/4`. LLVM does not call the `__sync_*` names that `s-bbarat` exports: rename and extend that unit.
* AVR: `__sync_*_4`, `__mulosi4`, and the usual avr-libgcc helpers.
* embedded: `malloc realloc free memcmp memcpy memmove memset`, `__gnat_getenv`, `__gnat_get_executable_load_address`, `_Unwind_*`. FSF takes them from newlib. Without libc add `s-memcom s-memcop s-memmov s-memset s-memtyp` from `gnat/common` to the embedded lists, and write an allocator that frees. `gnat/embedded/s-memory.adb` already locks around `malloc`.
* linker script: `__heap_start __heap_end __stack_start __stack_end __init_array_start/_end __fini_array_* __preinit_array_* __vectors`.

The four Ada memory routines compile without calling themselves, with and without `-fno-builtin` (MEASURED on rv64 at -O2). Keep `-fno-builtin` for them.

## 6. Target files (tier 3)

Take from master 854b50e. MEASURED: all RP2040, STM32F40x/F401 and Cortex-M files are byte-identical in FSF 16.1, master and restructuring, except `system-xi-arm.ads` and `system-xi-armv6m-*.ads` (section 4.1). Restructuring moves them to `src/arm/...` and writes template keys as `${KEY}`.

* Cortex-M common: `src/s-bbbosu__armv7m.adb` or `__armv6m`, `src/s-bbcppr__old.ads`, `src/s-bbcppr__armv7m.adb`, `src/s-bbcpsp__cortexm.ads`, `src/s-bbsumu__generic.adb`, `src/s-bcpcst__pendsv.adb`, `src/s-bcpcst__armvXm.ads`, `src/s-macres__cortexm3.adb`, `arm/src/breakpoint_handler-cortexm.S`.
* RP2040: `src/s-bbbosu__rp2040.adb` (SMP), `src/s-bbsumu__rp2040.adb`, `src/s-bcpcst__rp2040.adb`, `src/s-bbarat.ads/.adb` (change, 4.4), `arm/rpi/rp2040/*`.
* STM32F4: `arm/stm32/start-common.S start-rom.S start-ram.S common-ROM.ld common-RAM.ld s-stm32.ads setup_pll.adb`, `arm/lm3s/setup_pll.ads`, `arm/stm32/stm32f40x/*` or `stm32f401/*`, `src/s-bbpara__stm32f4.ads`.
* U54: `riscv/microchip/polarfiresoc/*`, `riscv/src/{context_switch.S,trap_handler_smp.S,riscv_def.h,s-bbripl.ads}`, `src/s-bbbosu__riscv.adb`, `src/s-bbcppr__new.ads`, `src/s-bbcppr__riscv.adb`, `src/s-bbcpsp__riscv.*`, `src/s-bbsumu__riscv.adb`, `src/s-bbsuti__riscv_clint.adb`, `src/s-bbpara__polarfiresoc.ads`, `src/s-bbbopa__polarfiresoc.ads`.

U54 facts from these files (READ): RAM 0x80000000, 128 MiB; CLINT 0x02000000, `mtime` at +0xBFF8 with 1 MHz, `mtimecmp` at +0x4000 + 8*hart, MSIP at +4*hart; PLIC 0x0C000000 with 185 sources, priority at +4*source, enables hart 0 at +0x2000, hart n at +0x2080 + 0x100*(n-1) (M) and 0x80 more (S), threshold at +0x200000 + 0x1000*context, claim at +4; hart 0 parked; stack 2 MiB per hart, 8 KiB interrupt stack; reset by 0xDEAD to 0x20002018. Start-up order: interrupts off, park hart 0, clear `mideleg/medeleg`, zero the registers, `gp`, stack per hart; hart 1 clears L2-LIM 0x08000000..0x08200000 and `.bss`, enables the FPU, calls `main`; harts 2 to 4 wait in `wfi` for MSIP, then `init_secondary_hart` and `__gnat_initialize_slave`.
`param64` gives each task 2 MiB of stack and 512 KiB of secondary stack by default, `param32` 4 KiB and 512 bytes. Make these a configuration value.

Licences (READ): boot2 sources and other bb-runtimes files GPL-3.0 with GCC exception; linker scripts GPL with a linking exception in their own words; `i-rp2040-*.ads` BSD-3-Clause (Raspberry Pi); STM32 SVD files only "Copyright (C) 2017, AdaCore" or no notice; the generated `boot2__*.S` no notice. The last two need a decision: regenerate them with a clear licence, or write the few registers by hand.

Nothing upstream for: RP2350, ESP32 family, ESP8266, Teensy, AVR beyond `system-xi-avr.ads`.

## 7. Steps

1. Copy `sources/tree/gnat` and `gnarl` to `runtimes/rts_sources/`, the lists and `provenance.csv` beside them.
2. One file for the compiler version (GNAT 16.1.0, gnat-llvm 16.1.7).
3. Check script in CI: every file has a row and every row a file; the hash matches; no basename twice in the directories of one leaf; every list name exists; `backport`, `patched` and `own` name a test. A separate job may fetch the upstream blob and compare it for `verbatim`.
4. Edits to tier-1 files only as `patched`, with the reason in the row.
5. When the compiler moves to GNAT 16.2: change the commit in `tree.py`, take the units of 4.3 at the same time.

## 8. Tests

* Compile all sets with `scripts/run.sh` (about 20 s to 2 min each here).
* Compare the `.ali` files with the lists after gprbuild (RTS-GUIDE section on evidence).
* Regression programs: heap sort at `Integer'Last`; big-number `(-2)**odd`; `'Valid` on NaN; packed-array comparison of 8-bit elements at odd addresses; `sqrt (2.0)` in both precisions on M33 (must return); two tasks using many FP registers on U54; two cores with one protected object on RP2040.
* Emulators: qemu-system-riscv64 `microchip-icicle-kit`, qemu-system-arm `netduinoplus2`; RP2040 SMP on a board, because the race of 4.4 depends on timing.
