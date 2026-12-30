# Exception propagation in the embedded profile with GNAT-LLVM

Marks: **MEASURED** = compiled and run here; **READ** = seen in the named source; **INFERRED** = my conclusion, not tested.

`W` = `<work>/research/exceptions` (scripts, sources, images).
Versions: gnat-llvm `embedded-targets` c85acd70, GCC 16.1.0 6afcc4f6, LLVM 21.1.8 2078da43e, Xtensa port 8c928b53c, bb-runtimes ba6bcc97, ada-machine `rts` 20e2408.

## 1. Result

| Core | Image | Unwinding | Result |
|---|---|---|---|
| Cortex-M4F | QEMU `netduinoplus2` | EHABI | **MEASURED: works**, with tasks |
| Cortex-M33 | QEMU `mps2-an505` | EHABI | **MEASURED: works**, with tasks |
| Cortex-M0 | QEMU `microbit`, code built for M0+ | EHABI | **MEASURED: works**, environment task only, 16 KB RAM |
| riscv64gc (U54) | QEMU `virt` | DWARF | **MEASURED: works**, with tasks |
| riscv32imc (as in the ESP32-C3) | QEMU `virt`, PolarFire runtime sources | DWARF | **MEASURED: works**, with tasks |
| Xtensa call0 (ESP8266, ESP32, S3) | QEMU `sim`, three CPU models | DWARF | **MEASURED with C++ code, not Ada**: works after four corrections, three of them in LLVM (section 6) |
| Xtensa windowed | - | own scheme | not possible with LLVM's tables; do not use |

Nothing ran on silicon. The Ada images are the GCC 16.1 `embedded` runtime sources, recompiled with `llvm-gcc`, linked with `ld.lld`; no libgcc, no newlib, no GCC object.

The test program (`W/test/{callee,simple,tasks,full,tb}.adb`) covers: raise in a callee and handler in the caller; name and message; failed index check; reraise through a controlled object; `Exception_Information` with traceback; 20 raises with live floating-point values; two tasks with 50 double raises each that switch tasks *inside* the handler; an unhandled exception that reaches the last chance handler. All application levels from `-O0` to `-O3 -gnatn` pass on M4 and riscv64.

## 2. Decisions to build in

1. **Unwinder: LLVM libunwind 21.1.8, bare metal, for every target.** Licence Apache-2.0 WITH LLVM-exception. Vendor `libunwind/include` and `libunwind/src`.
   - GCC's DWARF unwinder cannot be used with clang on RISC-V. **MEASURED**: `__builtin_init_dwarf_reg_size_table` is an error, and `__builtin_eh_return` compiles *without a diagnostic* into code that does not return to the handler.
   - GCC's EHABI unwinder does work on Cortex-M4 with clang (**MEASURED**, `W/scripts/gccarm.sh`): 1.4 KB smaller, 240 bytes less stack per raise. It needs edited assembly (`.force_thumb`) and a second unwinder to maintain. Not worth it.
2. **Personality routine: `__gnat_personality_v0`** from GCC 16.1 `gcc/ada/raise-gcc.c` plus `gcc-16-arm-clang-raise-gcc.patch`. The patch is required on ARM. `gcc-16-arm-clang-unwind-h.patch` concerns only `tracebak.c`, which bare metal does not use.
3. **`System.Exceptions.Machine`**: `s-excmac__arm` on ARM, `s-excmac__gcc` elsewhere. **`System.Traceback`**: `s-traceb__armeabi` on ARM, `s-traceb__dwarf` elsewhere.
4. **No newlib.** Our own `System.Memory` with a real `Free`, plus `s-memcpy/-set/-mov/-com` in Ada from the light runtimes.
5. **Xtensa: call0 on all three chips**, as in the espressif plan. This now has a second reason: only call0 can be unwound.
6. `light` and `light-tasking` keep `No_Exception_Propagation`, contain no unwinder and discard the tables.

## 3. File list per embedded runtime

| File | Origin | Change |
|---|---|---|
| `raise-gcc.c` | `<build>/gcc161/gcc/ada/` | apply the patch from `<checkouts>/gnat-llvm/llvm-interface/patches/` |
| `raise.h`, `tconfig.h`, `tsystem.h` | FSF embedded runtime `gnat/` | none; `tsystem.h` already defines `HAVE_GETIPINFO`, do not pass it with `-D` |
| `unwind-pe.h` | `<checkouts>/gnat-llvm/llvm-interface/include/` | none. GCC's own copy does not compile with clang's `unwind.h` |
| `unwind.h` | clang resource directory | do **not** put libunwind's `include` on the path for `raise-gcc.c`: its exception class type conflicts |
| `a-except`, `a-exexpr`, `a-exextr`, `a-exexda`, `a-exstat`, `a-excach`, `s-exctab`, `s-stalib`, `s-soflin` | FSF embedded | none |
| `s-traceb.adb` | FSF embedded | `Skip_Frames + 1` becomes `Skip_Frames` (section 7) |
| `s-memory.adb` | write | see `W/src/common/s-memory.adb`; section 8 |
| libunwind: `libunwind.cpp`, `UnwindLevel1.c`, `UnwindLevel1-gcc-ext.c`, `UnwindRegistersSave.S`, `UnwindRegistersRestore.S`, on ARM also `Unwind-EHABI.cpp` | LLVM 21.1.8 | Xtensa patch only |
| shims `assert.h`, `inttypes.h`, `stdio.h`, `stdlib.h`, `string.h` | `W/shim/c`, 821 bytes in all | none |
| compiler-rt builtins | LLVM 21.1.8 | see the builtins plan |

Leave out `g-cppexc`, `g-cppstd`, `g-cstyin` (C++ exceptions): gnat-llvm answers "Convention C++ not supported". On 32-bit targets also leave out the 128-bit units (61 units, `s-*128*`, `i-cexten`).

The C++ files need the clang driver only; no C++ library, no static constructors. If the project build must stay with `Ada`, `Asm_Cpp` and `C`, compile them with `clang -x c++` through a C naming exception, or ship them in an extending library project.

## 4. Commands (all MEASURED)

Target switches:

| Target | clang | llvm-gcc |
|---|---|---|
| M4F | `--target=thumbv7em-none-eabihf -mcpu=cortex-m4` | same |
| M33 | `--target=thumbv8m.main-none-eabihf -mcpu=cortex-m33` | same |
| M0+ | `--target=thumbv6m-none-eabi -mcpu=cortex-m0plus` | same |
| rv64 | `--target=riscv64-none-elf -march=rv64gc -mabi=lp64d -mcmodel=medany` | same |
| rv32 | `--target=riscv32-none-elf -march=rv32imc_zicsr -mabi=ilp32` | `--target=riscv32-none-elf -mm -mc -mabi=ilp32` |

**On riscv32 gnat-llvm silently ignores `-march`** and generates plain rv32i, with calls to `__mulsi3`. `Get_Features` in `llvm_wrapper.cc` has a case for `riscv64` only (READ, line 2243). `-mm -mc`, or `-mcpu=`, work. The espressif plan lists `-march=rv32imc_zicsr` for `llvm-gcc`: correct that line, or fix the compiler first. Check every image with `llvm-readelf -A`.

Libunwind (`T` = target switches):
```
UF="$T -Os -ffreestanding -ffunction-sections -fdata-sections -funwind-tables -DNDEBUG
    -D_LIBUNWIND_IS_BAREMETAL -D_LIBUNWIND_HAS_NO_THREADS -D_LIBUNWIND_IS_NATIVE_ONLY
    -D_LIBUNWIND_NO_HEAP -D_LIBUNWIND_REMEMBER_STACK_ALLOC
    -isystem shim/c -Ilibunwind/include -Ilibunwind/src"
clang $UF -std=c++17 -nostdinc++ -fno-exceptions -fno-rtti -fno-threadsafe-statics -c libunwind.cpp
clang $UF -std=c++17 -nostdinc++ -fno-exceptions -fno-rtti -c Unwind-EHABI.cpp     # ARM only
clang $UF -fexceptions -std=c99 -c UnwindLevel1.c
clang $UF -fexceptions -std=c99 -c UnwindLevel1-gcc-ext.c
clang $UF -c UnwindRegistersSave.S ; clang $UF -c UnwindRegistersRestore.S
```
With the two heap macros it needs only `memcpy`, `memset`, `abort` and the linker symbols. Without them it calls `malloc`. MEASURED with both macros: M4F and rv32; the rv64 and M33 images were built without them.

Personality:
```
clang $T -O2 -ffreestanding -ffunction-sections -fdata-sections -fexceptions -funwind-tables -std=gnu11
      -DIN_RTS -Dinhibit_libc -isystem shim/c -Iunwind-pe -Ignat -c raise-gcc.c
```

Runtime units:
```
llvm-gcc $T -c -O2 -ffunction-sections -fdata-sections -gnatg -gnatp -gnatn2 -nostdinc -Ignat -Ignarl X.adb
```
`a-except.adb` and `s-traceb.adb` in addition with `-O1 -fno-inline` (as in GNAT's own makefile).

Bind and link:
```
llvm-gnatbind -E -nostdlib -nostdinc -aO$ADALIB -aI... main.ali -o b__main.adb
ld.lld --gc-sections --eh-frame-hdr --target2=abs -T common-ROM.ld *.o <unwind objects> libgnat.a builtins.a   # ARM
ld.lld --gc-sections --eh-frame-hdr               -T ram.ld        *.o <unwind objects> libgnat.a builtins.a   # RISC-V
```
`gnatbind -E` stores tracebacks in the occurrence.

Run:
```
qemu-system-arm     -M netduinoplus2 -nographic -monitor none -serial none -semihosting-config enable=on,target=native -kernel x.elf
qemu-system-arm     -M mps2-an505    ... same      (flash 0x10000000, RAM 0x38000000: W/ld/m33/memory-map.ld)
qemu-system-arm     -M microbit      ... same
qemu-system-riscv64 -M virt -smp 2 -bios none -m 256M ... same
qemu-system-riscv32 -M virt -smp 2 -bios none -m 256M ... same
```
Everything in one step: `W/scripts/{rts,lu,builtins,link,run}.sh`. Semihosting is only the measuring instrument; the product uses the FIFO console.

`microchip-icicle-kit` in QEMU 8.2: `-bios none -kernel` starts at 0x20220000 instead of our code. I did not get a complete run there. Use `virt` in CI.

## 5. Linker rules

**ARM.** The FSF `common-ROM.ld` works unchanged:
```
.ARM.extab : { *(.ARM.extab* .gnu.linkonce.armextab.*) } > flash
. = ALIGN(4);
PROVIDE_HIDDEN (__exidx_start = .);
.ARM.exidx : { *(.ARM.exidx* .gnu.linkonce.armexidx.*) } > flash
PROVIDE_HIDDEN (__exidx_end = .);
```
`--target2=abs` is **required**. lld's default is `got-rel`; then no handler is found and an orphan `.got` lands at `__heap_start` (MEASURED). `ld.bfd` for `arm-eabi` uses `abs`, which is why the FSF runtime never needed the switch. Put it in the runtime's linker switches, not in the user's project.

**RISC-V and Xtensa.** This closes issue 38:
```
.eh_frame_hdr : { *(.eh_frame_hdr) } > flash
__eh_frame_hdr_start = SIZEOF(.eh_frame_hdr) > 0 ? ADDR(.eh_frame_hdr) : 0;
__eh_frame_hdr_end   = SIZEOF(.eh_frame_hdr) > 0 ? ADDR(.eh_frame_hdr) + SIZEOF(.eh_frame_hdr) : 0;
.eh_frame : { __eh_frame_start = .; KEEP (*(.eh_frame)) __eh_frame_end = .; } > flash
.gcc_except_table : { *(.gcc_except_table .gcc_except_table.*) } > flash
```
The header is made by the linker, so `--eh-frame-hdr` is needed as well. lld should drop the frame entries of removed functions despite `KEEP` (INFERRED; check with `llvm-objdump --dwarf=frames`).

lld rejects GNU memory attributes such as `(wxa!ri)`; write `(rwx)`.

`light` and `light-tasking`: `/DISCARD/ : { *(.eh_frame*) *(.gcc_except_table*) }`, on ARM also `.ARM.exidx*` and `.ARM.extab*`.

## 6. Xtensa

Proof (`W/scripts/xt.sh`, `W/test/xt.cpp`): C++ throw, catch, cleanup, rethrow, a frame with `alloca`, 20 passes with all callee-saved registers live, backtrace, and an exception without handler. Compiled with Espressif's clang 21.1.3. Passes for `esp8266` at `-O0`, `-Os`, `-O2`, for `esp32` at `-O2` and `esp32s3` at `-Os`, both without the `windowed` feature.

Four corrections are needed. For the first two I corrected the compiler's assembly output with `W/scripts/cfifix.py`; the third I bypassed in the test. **The LLVM source changes below are not compiled yet.** All three bugs are in upstream LLVM or its Espressif port, present in the tree on branch `xtensa-21.1.8`.

1. **Wrong save offsets in the tables.** The stack size is rounded up to 16, but `.cfi_offset` uses the offsets from before the rounding. Example: frame 16, a0 stored at `a1+4`, table says `CFA-4` instead of `CFA-12`. `llvm/lib/Target/Xtensa/XtensaFrameLowering.cpp`, `emitPrologue`, call0 branch:
   ```
   -        int64_t Offset = MFI.getObjectOffset(I.getFrameIdx());
   +        int64_t Offset = MFI.getObjectOffset(I.getFrameIdx()) -
   +                         (int64_t)(StackSize - PrevStackSize);
   ```
2. **Wrong return address column.** `MCTargetDesc/XtensaMCTargetDesc.cpp:366`: `InitXtensaMCRegisterInfo(X, Xtensa::SP)` must name `Xtensa::A0`. Today the CIE says a1.
3. **Wrong exception data registers.** `clang/lib/Basic/Targets/Xtensa.h:134`: `getEHDataRegisterNumber` returns 0 and 1, that is a0 and the stack pointer. The back end expects a2 and a3 (`XtensaISelLowering.cpp:420-430`). Return `RegNo + 2`. Without this the program hangs after the first catch (MEASURED).
4. **libunwind has no Xtensa.** `W/libunwind-xtensa-call0.patch` adds it (about 100 lines): registers a0-a15 and pc, context 9 and cursor 15 double-words, `__unw_getcontext`, `jumpto`. `jumpto` changes a1 last, because an interrupt could overwrite the saved state below the new stack pointer.

Smaller point: `clang -S` prints register names in CFI directives that the assembler rejects (`q0`, `a12`). It matters only when going through assembly text.

Regression test for the port: compile `int g (int x) { return f (x) + a; }` with `-mcpu=esp8266 -O2 -funwind-tables`, then compare `llvm-objdump --dwarf=frames` with the `s32i` offsets; return column must be 0.

Start code: set a0 to 0 before the first call and before entering a task body, so that a backtrace ends.

**Windowed is ruled out**: LLVM describes only the CFA there; the caller's registers lie in the window save areas. libgcc's `unwind-dw2-xtensa.c` handles that, but relies on `__builtin_eh_return`, which the LLVM back end does not implement for Xtensa (READ).

**ESP8266**: about 22 KB of unwinder with tables plus several KB of stack per raise (not measured) is a poor fit for its RAM unless the code runs from flash. Offer `light` and `light-tasking` first (INFERRED).

After the port is built, repeat the test with real Ada. The Ada-specific part, `raise-gcc.c`, is the same source that already works on RISC-V.

## 7. Traps found, with their remedy

1. **Volatile_Full_Access, compiler bug (MEASURED).** An aggregate assigned to such a record *through a renaming or `for R of A loop`* becomes four byte stores with undefined upper bits instead of one word store. Reproducer `W/obj/v/vfa.ads`, `vfa.adb`, `llvm-gcc -Os`, riscv64. Assignment through an index is right. Until it is fixed: no renamings of registers, no `of` loops over registers, and prefer a modular type. This can break any driver, not only exceptions.
2. **PLIC start-up** (`s-bbripl.adb`): array aggregates become 64-bit `memset` stores; QEMU faults at 0x0C002080 (issue 37). Write register by register. `Claim_Complete` was not volatile in the original. Corrected copy: `W/merged/rv/gnarl/s-bbripl.adb`.
3. **Lost first traceback entry.** libunwind's `_Unwind_Backtrace` does not report itself as GCC's does. Remove the `+ 1` in `s-traceb.adb`. MEASURED: afterwards the raising procedure is first, as in the GCC reference image. `a-excach.adb` needs no change.
4. **Traceback addresses are return addresses.** On ARM bit 0 is set. A call that does not return can be the last instruction, so the address may belong to the next function. The host tool must look up `address - 2` on ARM, `address - 1` elsewhere.
5. **ARMv6-M with LLVM's assembler.** `s-bbcppr.adb`: `orr` must be `orrs`. `s-bbbosu.adb`: `msr BASEPRI` is assembled even though the call is behind `if not Is_ARMv6m`; give v6-M its own body. MEASURED: both stop the build. My measurement copy replaces it with `nop`; do not ship that.
6. **Atomic calls.** M0+ and rv32imc link only with `__atomic_load/store/exchange/fetch_add/fetch_sub` of 1 and 4 bytes. `W/rt/atomic.c` masks interrupts. RP2040 needs a hardware spinlock besides, because of its second core.
7. **Stack.** One raise with traceback uses:

| | with libunwind |
|---|---|
| Cortex-M4F | 1.5 KB |
| rv32imc | 4.4 KB |
| rv64gc | 6.2 KB |

   A riscv64 task with 8 KB overflowed silently at `-O0`; 16 KB passed. Default task stack: 4 KB on Cortex-M, 8 KB on rv32, 16 KB on rv64. No stack checking exists, so document it.
8. **Interrupt handlers must not propagate.** Unwinding across the interrupt entry is not described by any table. The FSF kernel's rule stays: a handler that raises ends in the last chance handler. Not tested.

## 8. Heap and exceptions

Each raise allocates an occurrence (`new GNAT_GCC_Exception`, about 0.5 KB) and frees it when the handler ends. With an allocator that never frees, the M4 image hung after about 200 raises: `Storage_Error` itself needs a new occurrence and recurses without end (MEASURED).

- `System.Memory.Free` must really free. My version is first fit with merging of neighbours.
- **To write:** a static reserve of a few occurrences in `a-exexpr.adb`, used when the heap returns null. Then `Storage_Error` can be raised with an empty heap, and exceptions work with `__heap_size = 0`. Size: number of tasks plus one, as a runtime parameter. The search in the pool is small and free of pointer arithmetic, so it suits SPARK.
- Lock the heap by the soft links. libunwind itself no longer uses it.

## 9. Size (text, whole image; runtime at -O2, test program at -O2 or -Os)

| Image | Bytes |
|---|---|
| `simple` M4F, GNAT-LLVM | 31,560 |
| `simple` M4F, FSF GCC with newlib | 31,208 |
| `simple` M33 / M0+ (-Os) | 31,872 / 29,748 |
| `full` with tasks, M4F | 38,386 |
| `simple` rv64 / rv32 | about 54,000 / 53,624 |
| `full` with tasks, rv64 / rv32 | 62,890 / 63,472 |

libunwind alone: 4 to 6 KB on ARM, about 20 KB on RISC-V and Xtensa, plus 1 to 2 KB of bss there. So `embedded` fits all listed Cortex-M chips and the C3.

## 10. Order of work and tests

1. Vendor libunwind, shims, `raise-gcc.c` with its patch; add linker rules and `--target2=abs`.
2. Apply traps 2, 3, 5, 6; write `s-memory.adb` and the occurrence reserve.
3. Port `W/test/full.adb` and `tb.adb` to the FIFO console as the runtime's exception test.
4. CI: M4F, M33, M0, rv64 and rv32 in QEMU as above. Compare output, exit code, and the symbols of the first traceback entry. Add: raise with an empty heap, 1000 raises, raise from a nested handler, `Ada.Exceptions` occurrence copied between tasks.
5. gnat-llvm pull request: riscv32 `-march`, Volatile_Full_Access, and the three Xtensa corrections in the LLVM patches.
6. Xtensa: rebuild, then in `W/scripts/xt.sh` call the new clang directly instead of `xtcc.sh` (which goes through assembly text) and leave out `-DEHREG0/1`. It must pass. Then the Ada test.
7. Boards: the image must report through the FIFO. First the STM32F4 and RP2350, then the C3 and PolarFire.
