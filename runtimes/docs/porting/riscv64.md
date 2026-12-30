# Bare-metal runtime for the SiFive U54: PolarFire SoC (microchip-icicle-kit), and the FU540

Labels: **MEASURED** compiled and run here; **READ** from source, with the place; **INFER** a conclusion that nothing here has checked.
All runs are in QEMU 8.2.2. No board was used. A pass in QEMU says nothing about clocks, ECC memory, PMP, caches or the real bus.

Paths: `W` = `<work>/research/riscv64` (all experiments; own work unless a file header says otherwise),
`S` = `<checkouts>/ada-machine/rts-spikes`, `FS` = `<build>/tc/riscv/riscv64-elf/lib/gnat` (FSF GNAT 16.1.0),
`BM` = AdaCore/bb-runtimes master `854b50ec30e7abb1874e56e0a1c5b32b76d40137`, `BR` = its branch release/bb-runtimes-restructuring `ba6bcc9788958ef358bb0caa734966e113ddebc8`,
`HSS` = polarfire-soc/hart-software-services `5e3f86966381ee9acb94969d0e18ad666f272a30` (MIT), QEMU source 11.1.3.

## 1. Result

1. The spike runtimes build with GNAT-LLVM 16.1.7 and `ld.lld`, without libgcc, compiler-rt or libc for light and light-tasking. With the repairs below, tasking, protected objects, delays, an external interrupt, FPU preemption and exception propagation pass in QEMU (section 2).
2. The issue 37 repair as written for GCC is **not enough for GNAT-LLVM**. A second defect follows it: a `Volatile_Full_Access` record with unused bits is written byte by byte. Use whole 32-bit scalars for PLIC registers.
3. Issue 38 has an exact cause: the bare-metal GNU ld of FSF GNAT has no `--eh-frame-hdr` option at all. `ld.lld` has it, and `exceptions_test` passes.
4. Issue 39: all four U54 harts work once `mtimecmp` and the PLIC context follow the hart. With the literals, hart 2 gets an endless timer interrupt.
5. `fcsr` (rounding mode, exception flags) is not per task in any upstream version. Repair written and measured.
6. SMP: bb-runtimes master has it, always on. A four-hart test **failed 19 of 20 runs**. I found why (context switch on the interrupt stack in the IPI handler, plus lost wake-ups). With the repair 259 of 260 runs passed; the one failure is not explained (section 9).
7. FU540 (`sifive_u`) is a cheap second target: the same sources with 53 PLIC sources and another console and RAM address.

## 2. Measurements

Build: `W/scripts/build.sh gcc|llvm TEST PROFILE FIX OUT [ld args]`; run: `W/scripts/run.sh ELF SECONDS`; repeat: `W/scripts/rep.sh ELF N SECONDS`.
RTS sources = spike leaf + spike support + FSF 16.1. Loaded at 0x0800_0000 (L2 LIM); all five harts started at the entry point.

| Image | GCC 16.1.0 | GNAT-LLVM 16.1.7 |
|---|---|---|
| tasking_test, unchanged | store fault, tval 0x0C002080, 8 bytes (issue 37) | the same fault |
| tasking_test, enables cleared one by one | PASS, text 13654 | store fault, tval 0x0C000007, 1 byte (new) |
| tasking_test, PLIC with full 32-bit registers | PASS, text 13622 | PASS, text 18024 |
| protected_test | PASS, 14982 | PASS, 19848 |
| irq_test (new): MMUART0, source 90, and FPU preemption | PASS | PASS, for each of harts 1, 2, 3, 4 |
| the same with FSF's context_switch.S | not run | FAIL, FPU registers (upstream 86367b9 needed) |
| csr_test (new): fcsr per task | not run | FAIL unchanged; PASS with `W/patches/fcsr.diff` |
| exceptions_test, embedded | does not link, see 5 | PASS, 18 checks, text 61660 |
| textio_test, light | not run | output correct up to the prompt; it then waits for input, which I did not send |
| fpu_context_test, light | not run | PASS, text 6244 |
| tasking_test, protected_test on `-M sifive_u`, DRAM | not run | PASS |

What differs from the GCC build (MEASURED):

* Text is about a third larger at `-O2` (18024 against 13622). No tuning tried.
* `Volatile_Full_Access` records with a gap, see 4.2.
* No `-fno-tree-loop-distribute-patterns`. At `-O2` the FSF units `s-memset`, `s-memcop`, `s-memmov`, `s-memcom` do not call themselves. Keep `-fno-builtin` for them.
* lld rejects `KEEP(SORT_BY_NAME(*)(.ctors))` in `S/rts_support_mpfs/ld/place-*.ld`. Drop `.ctors/.dtors`.
* `.section .start` without flags is not allocatable for LLVM, and the link fails with `R_RISCV_BRANCH out of range`. Write `.section .start,"ax",@progbits`.
* The default code model is medlow. Always pass `-mcmodel=medany`: DDR lies at 0x8000_0000.
* `Long_Long_Float` is 64 bits with 15 digits, `Standard'Maximum_Alignment` 16. Equal to the FSF GCC; no quad-float library is needed.

## 3. Switches

```
--target=riscv64-unknown-elf -march=rv64imafdc_zicsr_zifencei -mabi=lp64d -mcmodel=medany
-ffunction-sections -fdata-sections            (runtime: also -gnatg -gnatp -gnatn2, -O2)
-fno-builtin                                   (only s-mem{set,cop,mov,com})
ld.lld --gc-sections  [embedded: --eh-frame-hdr]
```
Assembly through `clang -c` with the same `-march/-mabi`, or `fsd` is rejected.
E51 (hart 0) is rv64imac with no FPU. This library cannot run there. Refuse `Harts_Mask` bit 0 (section 6).

## 4. Issue 37: PLIC initialisation

### 4.1 Cause
`Initialize` in `s-bbripl.adb` assigns aggregates; both compilers make 64-bit stores of them. QEMU's PLIC accepts 4 bytes only (READ, `hw/intc/sifive_plic.c`). BM and BR still have the aggregates.

### 4.2 Second cause, GNAT-LLVM only
`Priority_Register` is `record P : Priority_Type (3 bits) end record with Volatile_Full_Access, Size => 32`. MEASURED accesses for `R := (P => V)` / `R.P := V` / read:

| Form | GCC | GNAT-LLVM |
|---|---|---|
| record with a 29-bit gap | sw / lw sw / lw | **sb sb sb sb / lbu sb / lbu** |
| the same record, gap named as a component | sw / lw sw / lw | sw / lwu sw / lwu |
| packed Boolean array of 32, modular type | sw, lw | sw, lw |

`-O0` and `-O2` agree. Reproducer: `W/vfa/{vfa.ads,gen.py,go.sh}`.
Likely place (READ, not tried): `Create_Bitfield_Field` in `<checkouts>/gnat-llvm/llvm-interface/gnatllvm-records-create.adb` line 1640 and on. For a full-access record it widens the bit-field only to the *last component*, so 3 bits become an `i8`. It should widen to the size of the record. Any register description with an unnamed gap is affected, on **every target**; a check over all register packages is advisable. Until the compiler is repaired: name every gap, or use scalars.

### 4.3 Repair
Take `W/hartx/s-bbripl.adb` (one hart) or `W/smp/s-bbripl.adb` (hart from `mhartid`). MEASURED with both compilers. Its design:

* `type Register is mod 2**32 with Size => 32, Alignment => 4, Volatile_Full_Access;` for everything;
* one index, the *context*: 0 for hart 0, `2*h - 1` for M-mode of hart h. This also gives BM 119fb473, which FSF 16.1 and BR lack;
* `Initialize`: all enables 0, threshold of all nine contexts 7, all priorities 0, then the threshold of the own context 0. HSS `PLIC_init_on_reset` does the same (READ, `mss_plic.h`), because the PLIC state is random after power-up;
* a secondary image (AMP) must clear only its own context, and only the priorities of the sources it uses. The primary owns the rest.

`PLIC_Nbr_Of_Sources` must be **186**, not 185 (READ: `Interrupt_Range` 1 .. 186; HSS `MAX_PLIC_INT` = 186, bus error unit of hart 4). FSF, BR and BM all have 185, so the priority of source 186 is indexed out of bounds and is never cleared.

Then set the three `xfail` rows in `S/tests/tests.list` to `pass`.

## 5. Issue 38: exceptions

Cause, MEASURED: `riscv64-elf-ld --eh-frame-hdr` answers "unrecognized option" (binutils 2.46.1 configured for bare ELF). GCC therefore cannot produce the table that `unwind-dw2-fde-bb.c` searches. The empty output section in the linker script hides this.

With GNAT-LLVM: LLVM libunwind plus `ld.lld --eh-frame-hdr`. `exceptions_test` passes. What it took (`W/scripts/build.sh`, `W/emb`, `W/lu`; the unwinder set-up comes from the exceptions work in `research/exceptions`):

* libunwind (`libunwind.cpp UnwindLevel1.c UnwindLevel1-gcc-ext.c UnwindRegistersSave.S UnwindRegistersRestore.S`) with `-D_LIBUNWIND_IS_BAREMETAL -D_LIBUNWIND_HAS_NO_THREADS -D_LIBUNWIND_IS_NATIVE_ONLY`;
* `raise-gcc.c` from that work, `adaint-xi.c`, `strlen`, the four `s-mem*` units and a real `s-memory.adb` (no newlib);
* `s-init.adb` must be in the library explicitly: nothing refers to it by `with`, and the link fails with `__gl_*` and `__gnat_initialize` undefined;
* linker script symbols `__eh_frame_start/_end`, `__eh_frame_hdr_start/_end`, `__heap_start/_end`; `.eh_frame` with `KEEP`; `.gcc_except_table`.

Until that is in the repository, take `provides = ["gnat_rts=3.0.0"]` out of `embedded_mpfs/alire.toml`.

## 6. Issue 39: configuration

MEASURED: mask 4 with the literals `16#4008#` and `PLIC_Hart_Id = 1` gives over 320 000 timer interrupts in 6 s and no output. With values from the mask, harts 1 to 4 pass.

In `s-bbbopa.ads` (complete in `W/hartx/s-bbbopa.ads`):
```ada
PLIC_Hart_Id : constant :=
  1 * Boolean'Pos (MPFS_Runtime_Config.Harts_Mask = 2)
  + 2 * Boolean'Pos (MPFS_Runtime_Config.Harts_Mask = 4)
  + 3 * Boolean'Pos (MPFS_Runtime_Config.Harts_Mask = 8)
  + 4 * Boolean'Pos (MPFS_Runtime_Config.Harts_Mask = 16);
CLINT_Mtimecmp_Offset : constant := 16#4000# + 8 * PLIC_Hart_Id;
```
In `mpfs_config_checks.ads`, one `Compile_Time_Error` each:

* `Harts_Mask not in 2 | 4 | 8 | 16` while there is one hart per image. With SMP: also masks of adjacent harts. Never bit 0.
* `Privilege /= m_mode`: "not implemented".

In `alire.toml`: `Harts_Mask` values = "2","4","8","16" only; remove `Privilege`. A variable with one value misleads. Add one row per refused value to `S/tests/negative/cases.list`.
Proposed check at start (INFER): stop in the last chance handler if `mhartid` is not `PLIC_Hart_Id`. It cannot happen behind the gate in `start.S`, but costs three instructions.

## 7. Issue 43: time on the board

READ, HSS `mss_pll.c: set_RTC_divisor` and `mss_sysreg.h`: `mtime` counts the "RTC clock", made from the external reference clock by **RTC_CLOCK_CR, 0x2000_200C**: bits 11..0 divider, bit 16 enable. Turn the enable off, write the divider, turn it on. Reference 125 MHz on the Icicle Kit (`ICICLE_MSS_mss_cfg.xml`), so 125 gives 1 MHz. The reset divider assumes 100 MHz. The RTC clock must stay below twice the AXI clock.

INFER: `mtime` reads 0 in idle boot mode because the enable is off, and **no PLL is needed**. First board experiment, by debugger before start:
```
set {int}0x2000200C = 125
set {int}0x2000200C = 0x1007D
x/2gx 0x0200BFF8        twice, one second apart: expect a difference near 1000000
```
`MPFS_MSS_Init.Set_RTC_Divisor` (`S/mpfs_pac/src/mpfs_mss_init.adb:51`) already does it, before the PLL work.

Repair:
1. In the runtime, `Boot_Role = primary` only: if the enable bit is 0, program the divider from a configuration value `Reference_Clock_Hz` (125_000_000) in `Initialize_Board`. One register, and tasking then works without a boot stage. If the bit is set, a boot stage owns the clock: leave it. A secondary never touches it.
2. Read `mtime` twice with a bounded loop. If it does not move, call the last chance handler with "mtime does not count". A runtime that hangs in the first delay is the fault reported in the issue.
3. PLL, DDR, eNVM timing: stay in `mpfs_pac`, not in the runtime. Its open defects are in the header of `mpfs_mss_init.ads`. The 500 ns delay counts 5 cycles; at 80 MHz it must be 40.
4. Clock rate test: compare `mtime` with `mcycle`, or on the board with the host clock over 10 s, bound 1 %. The present bound of 500 ms sees nothing.

The misaligned load in `Delay_Until` remains unexplained. For the next occurrence the trap handler must keep `mcause`, `mepc`, `mtval`, `ra`, `sp` (section 8). INFER: state left from before the load is a candidate, since `start.S` sets no `mtvec`, and LIM is ECC memory that must be written before it is read.

## 8. Start-up, traps, FPU context, timer, PMP

### Start sequence (`start.S`)
From the spike, with these additions. READ from HSS `mss_entry.S` and `application/crt.S` unless marked.

1. `gp` (norelax), `mstatus.MIE` off, `mie = 0`, `mip = 0`.
2. **`mtvec` := a small early handler, read back.** Today a fault before `main` jumps to 0 and loops.
3. **`mideleg = medeleg = 0`, `satp = 0`, `mscratch = 0`, `pmpcfg0 = pmpcfg2 = 0`.** HSS says that these come up random. U54 only: E51 has no delegation registers.
4. Gate: bit `mhartid` of `Harts_Mask`; else `wfi` loop.
5. `sp`; write the stack before use on LIM/DTIM (ECC), then `.data` copy with 64-bit steps, `.bss` clear including the interrupt stacks.
6. `mstatus.FS = Initial`, `fcsr = 0`.
7. `main`, `__gnat_exit`: 0xDEAD to 0x2000_2018 for a primary, `wfi` for a secondary.

Do not clear all of LIM, as BM's `start-ram.S` does: it erases an image that runs there. Clear only `.bss` and stack.

### Trap entry
FSF, BR and BM: direct mode, 64-register frame on the interrupt stack, `tp` as scratch (no TLS), `mepc` in `s1`. Keep it. Changes:

* `Code := Cause and 16#0F#` in `s-bbcpsp.adb` maps local interrupt 23 to the timer. Use all bits below the interrupt bit.
* Exceptions `raise Program_Error` from the trap, and `Code'Img` needs the secondary stack. Call the last chance handler directly with cause, `mepc`, `mtval`.
* **fcsr**, MEASURED: two tasks with their own `fcsr` lost it 121 and 122 times in 200 switches, 0 times with `W/patches/fcsr.diff`. Free frame slot 3, one more word in `Context_Buffer` (offset 26*8), saved in both `trap_handler.S` and `context_switch.S`. Set the new field to 0 in `Initialize_Context`; the diff relies on `.bss`.
* `context_switch.S`: the version with `a1` for `fs0..fs11` (BM/BR 86367b9), never FSF's.

### Timer
`mtime` 0x0200_BFF8, `mtimecmp` 0x0200_4000 + 8*hart, 1 MHz, `Clock_Scale` 1. BM's `s-bbsuti__riscv_clint.adb` finds the hart by `mhartid`: use it. hi/lo/hi reading and lo=max, hi, lo writing are correct. On RV64 one 64-bit access replaces them; QEMU's CLINT accepts 8 bytes (READ, `riscv_aclint.c`).
MTIP is not masked by the PLIC threshold, so the timer acts as the highest priority.

### PLIC priorities
`Interrupt_Priority` 249..255 is PLIC 1..7. Threshold = priority - 248, limited to 0..7. Light: one interrupt priority, no handlers.

### PMP
The runtime runs in M-mode; unlocked entries do not affect it. Clear the configuration at start, nothing more. HSS `pmp_configure` takes the values from the board design. A stack guard with a locked entry is possible later; not in the first version.

### Memory layout

| Region | Address | Size | Use |
|---|---|---|---|
| L2 LIM | 0x0800_0000 | 1920K at reset | default for images over JTAG |
| Scratchpad | 0x0A00_0000 | by configuration | after a boot stage only |
| eNVM | 0x2022_0000 | 128K, image at +0x100 | execute in place, data in LIM |
| DDR cached | 0x8000_0000 | board | only after training; access before it hangs the hart |
| E51 DTIM | 0x0100_0000 | 8K | not used |

Linker script `W/ld/u54.ld` serves both linkers. Add `.got` inside `.data` (BM 5ef49d15).

### Registers

| Block | Address |
|---|---|
| CLINT MSIP | 0x0200_0000 + 4*hart |
| PLIC priority / pending | 0x0C00_0000 + 4*source / +0x1000 |
| PLIC enables | +0x2000 + 0x80*context |
| PLIC threshold / claim | +0x20_0000 + 0x1000*context / +4 |
| MSS_RESET_CR, RTC_CLOCK_CR | 0x2000_2018, 0x2000_200C |
| MMUART0..4 | 0x2000_0000, 0x2010_0000, _2000, _4000, _6000 |

Interrupt numbers for `a-intnam.ads` (READ, HSS `mss_plic.h`; bb-runtimes names only a few): L2 1-4, DMA 5-12, GPIO0/2 13-26, GPIO1/2 27-44, GPIO1 45-50, GPIO non-direct 51-53, SPI 54-55, CAN 56-57, I2C0 58-60, I2C1 61-63, MAC0 64-69, MAC1 70-75, DDR training 76, SCB 77, ECC 78-79, RTC 80-81, timers 82-83, eNVM 84, QSPI 85, USB 86-87, MMC 88-89, MMUART0..4 90-94, watchdog MVRP 100-104, watchdog time-out 105-109, fabric F2M 0..63 118-181, bus error E51 182, U54 183-186.

## 9. SMP on the U54

What bb-runtimes has. BR: a second target `polarfiresoc-smp`, described as not mature; PLIC still for hart 1 only. BM: one PolarFire runtime, always SMP (de44d5a4), PLIC per hart (119fb473), `__stack_size` per hart (9fc719d6). Files: `start-ram.S`, `trap_handler_smp.S`, `s-bbsumu__riscv.adb` (IPI by MSIP), `s-bbbosu__riscv.adb`, `s-bbcpsp__riscv.ad[sb]`, `s-bbsuti__riscv_clint.adb`. The common GNARL units of FSF 16.1 work unchanged apart from the points below.

Test (`W/test/smp4.ad[sb]`, `smp_test.adb`): four tasks on four harts pass a token by entries, contend on one protected object, then use their own timers.

| Version | pass / runs |
|---|---|
| BM files plus the section 4 PLIC, GCC / LLVM | 1/10, 0/10 |
| first repair, incomplete, GCC / LLVM | 16/20, 13/20 |
| full repair, LLVM | 60/60 and, with fair-lock fences, 40/40 |
| full repair with fences, GCC | 39/40, then 120/120 with a longer time limit |

The one failure after repair ended with all harts at work or finished and the counter at 72853 of 80000 when the 10 s limit ran out, on a loaded machine. INFER: slowness. A real fault is **not excluded**. The 120 later runs had a 50 s limit.

Limits of this result: the target files are BM's, but the common GNARL units are those of FSF 16.1, which may differ from what AdaCore ships with BM. The failure depends on timing: three earlier runs of the unrepaired GCC image gave two passes; the table was made on a machine under heavy load.

Defects in the upstream SMP, and the repair (`W/patches/smp-gnarl.diff`, `smp-bbbosu.diff`):

1. `Poke_Handler` ends in `Leave_Kernel`, which switches the context on the interrupt stack without moving `interrupt_stack_table`. The next trap overwrites the saved frame. Symptom: jump to 0. Only the trap exit may switch.
2. The served-entry callback calls `Wakeup`, whose own `Leave_Kernel` enables interrupts and may switch in the middle of the outer one. Repair for 1 and 2: a flag `Switch_Deferred` per CPU in `System.BB.Protection`.
3. Lost wake-up: `Served` sends no IPI if the target CPU runs at a higher priority, and nothing looks at the list when an interrupt handler ends. Look at it there.
4. READ/INFER, invisible in QEMU on x86: no fence between writing the list and reading the priority, and none in the hand-over of `Fair_Locks`. RISC-V allows both to reorder.

Points 1 and 2 may touch other SMP ports with a direct switch. ARM defers the switch to PendSV, so RP2040/RP2350 are not affected by 1. Point 3 is in common code (INFER): the RP2 work should run the token test.

Still to do for SMP: release of parked harts per mask, stacks per selected hart, CPU number to hart number if the mask does not start at hart 1, stress runs of an hour, board runs. About as much work as the single-hart runtime; do it second. Offer single-hart images (one per hart, AMP) first.

## 10. FU540 (`sifive_u`)

MEASURED: tasking and protected tests pass. Differences (`W/u540`): sources 53, 2 enable words, RAM 0x8000_0000, UART0 0x1001_0000 (source 4), no MSS reset register. CLINT, PLIC base, contexts, 1 MHz, hart numbers are equal. `-kernel` works there already with QEMU 8.2. BM has `riscv/sifive/fu540/svd/a-intnam.ads`.
Recommendation: one source set, two parameter packages. It gives a second independent emulator model in CI for little cost. Do not promise the HiFive Unleashed board without a test on one.

## 11. Files to write

| File | From |
|---|---|
| `s-bbripl.ads/.adb` | BM spec; own body, 4.3 |
| `s-bbbopa.ads` (mpfs, fu540) | spike, 6, 10 |
| `s-bbbosu.adb`, `s-bbsumu.adb`, `s-bbsuti.adb` | BM; `s-bbbosu` with 9 and the `mtime` start of 7 |
| `s-bbcppr.ad[sb]`, `s-bbcpsp.ad[sb]` | BM; trap changes, `FCSR` |
| `context_switch.S`, `trap_handler.S` | BM + fcsr |
| `start.S` | spike + 8 |
| `s-bbpara.ads`, `s-parame.ads` | spike; stack sizes from the configuration |
| `a-intnam.ads` | own, complete list of 8 |
| `system.ads` ×3 | BM `system-xi-riscv.ads`, `-sifive-sfp`, `-sifive-full` |
| `mpfs_config_checks.ads` | spike + 6 |
| `u54.ld` and one memory file per placement | `W/ld/u54.ld`, spike `memory-map` |
| `s-intloc.adb` | own: `csrrci mstatus, 8`; `Release` sets MIE only if it was set |
| `s-macres.adb` | own: reset register or park |

Common units come from the lists in `plans/sources/{light64,light_tasking64,embedded64}.lst`. The runtime contains no `s-textio` for a UART (D15).
SPARK: `System.Interrupt_Lock`, the priority/threshold and context arithmetic of the PLIC (pure functions, `Context`, `To_Threshold`, `To_Source_Priority`), the alarm splitting. Register access and assembly stay outside.

## 12. Tests

QEMU 8.2 (Ubuntu 24.04) on the Icicle machine ignores `-kernel` without `-dtb`:
```
qemu-system-riscv64 -M microchip-icicle-kit -smp 5 -m 2G -bios none -display none -monitor none \
  -device loader,file=X.elf,cpu-num=0 -device loader,addr=ENTRY,cpu-num=1   (… 2, 3, 4) -serial file:out
```
From 10.1 on `-bios none -kernel X.elf` (READ in 11.1.3; not run). `sifive_u`: `-bios none -kernel X.elf`.

The Text_IO FIFO has no reader in QEMU. Drain it in the test programs, not in the runtime: a small unit writes it to MMUART0, or semihosting. Let the script look for the verdict line, and also fail on any `desc=` fault in `-d int`.

Per change, light-tasking: tasking, protected, irq (source 90), FPU preemption, fcsr, on harts 1 and 4; embedded: exceptions; `sifive_u`: tasking. Nightly: SMP token test, 100 runs. Add sources 186 and 1 to the irq test as register checks. Negative builds of 6.
Not covered by QEMU: 7, ECC, eNVM, caches, PMP, real `fence` behaviour.

## 13. Steps

1. PLIC, sources 186, hart index, configuration checks; tests to `pass`.
2. `start.S`, trap changes, fcsr.
3. Build with GNAT-LLVM in `runtimes/`, FIFO console, `sifive_u` parameters.
4. Embedded with libunwind; only then `gnat_rts=3`.
5. `mtime` start and check; board session (section 7).
6. SMP with the repair, behind a mask value that the checks refuse until the stress test runs clean.

## 14. Licences and data

bb-runtimes and GNARL: GPL-3.0-or-later with the GCC Runtime Library Exception 3.1; linker scripts GPL with their own exception text. HSS: MIT; only addresses and sequences are taken, no code. QEMU: GPL-2, read only. LLVM libunwind: Apache-2.0 with LLVM exception.
DSGVO: no personal data is processed. Upstream commit metadata and `alire.toml` files contain names and e-mail addresses of maintainers; do not copy them into generated tables without need.
