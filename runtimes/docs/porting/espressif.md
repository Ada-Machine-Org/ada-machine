# Bare-metal runtimes for ESP32-C3, ESP8266, ESP32 and ESP32-S3

Plan for the engineer who writes the code. Every fact carries a label.

- **MEASURED**: run here on 2026-12-29; the files are in `R` (below).
- **READ**: taken from the source named; not run.
- **INFERRED**: my conclusion or proposal; check it before relying on it.

`R` = `<work>/research/espressif` (third-party clones and prototypes).
`IDF` = `R/esp-idf/components` (v5.5.2, commit 30aaf64524299d3bde422ca9a2848090d1bc5d0f).
`BBR` = `<work>/up/bbr` (bb-runtimes, commit ba6bcc9).

No board was available. "Works" below always means "works in the named QEMU".

## 1. Result in short

| Chip | Core | Boot + own start code, no second-stage loader | Alarm + interrupt | Context switch | Emulator |
|---|---|---|---|---|---|
| ESP32-C3 | RV32IMC | RAM and flash, in **Ada** (tc/llvm): MEASURED | SYSTIMER target 0 through the interrupt matrix: MEASURED | not run; reuse bb-runtimes RISC-V | `-M esp32c3` |
| ESP32 | LX6 | RAM and flash, in **C + assembly**, call0: MEASURED | TIMG0 LACT, level 3: MEASURED | call0, voluntary, with FPU load: MEASURED | `-M esp32` |
| ESP32-S3 | LX7 | same: MEASURED | SYSTIMER target 0, level 3: MEASURED | same: MEASURED | `-M esp32s3` |
| ESP8266 | LX106 | image file only built; **not booted anywhere** | CCOUNT/CCOMPARE0, level 1, in `-M sim -cpu lx106`: MEASURED | call0, voluntary: MEASURED | core only, no peripherals |

Not measured on any chip: pre-emptive switch from an interrupt, `light-tasking` as a whole, PLL set-up, watchdog behaviour, Ada on Xtensa (tc/llvm has no Xtensa back end yet).

Recommendations:

1. **call0 ABI on all three Xtensa chips** (section 3).
2. **"Simple boot"**: the ROM loads the RAM part only; our start code maps the flash and turns on the cache. No Espressif bootloader, no partition table (section 4).
3. Order of work: ESP32-C3, ESP32-S3, ESP32, ESP8266. The S3 shares SYSTIMER, the interrupt matrix style and watchdogs with the C3, and the core with the ESP32.

## 2. Compiler switches

### ESP32-C3 (MEASURED with <build>/tc/llvm, GNAT-LLVM 16.1.7)

```
llvm-gcc --target=riscv32-unknown-none-elf -march=rv32imc_zicsr -mabi=ilp32 -mforced-atomics
clang    --target=riscv32-unknown-none-elf -march=rv32imc_zicsr -mabi=ilp32      (assembly)
```

- `-mforced-atomics` is needed. Without it, an `Atomic` object becomes calls to `__atomic_load_4` / `__atomic_store_4`, which were undefined at link time.
- With it, RISC-V read-modify-write operations become `__sync_*` libcalls (READ: `RISCVISelLowering.cpp:1559-1567`). The runtime must provide those it uses, with interrupts masked (`csrrci mstatus, 8`).
- `memset` was undefined when an aggregate initialised an object. The runtime ships its own memory functions (`s-memset` etc.). Do not use aggregates on registers (issue #37).

### Xtensa

Back end used for the measurements: Espressif clang esp-21.1.3_20260408 binaries (`R/tcesp`). The port in `<build>/llvm-work/llvm-project`, branch `xtensa-21.1.8`, commit 8c928b53c, comes from the same sources, but was not built when I measured.

| Chip | clang (MEASURED) | llvm-gcc (INFERRED, test first) |
|---|---|---|
| ESP32 | `--target=xtensa-none-elf -mcpu=esp32 -Xclang -target-feature -Xclang -windowed` | `--target=xtensa-none-elf -mcpu=esp32 -mno-windowed` |
| ESP32-S3 | same with `-mcpu=esp32s3` | same with `-mcpu=esp32s3 -mno-windowed` |
| ESP8266 | `-mcpu=esp8266`, plus `+forced-atomics` as above | `-mcpu=esp8266 -mforced-atomics` |

- `-mno-windowed` and `-mforced-atomics` are not clang options for Xtensa (MEASURED: "unknown argument"). In llvm-gcc `-m<x>` / `-mno-<x>` become `+<x>` / `-<x>` (READ: `<checkouts>/gnat-llvm/llvm-interface/gnatllvm-codegen.adb`, about lines 229-331).
- Assemble the start file **with** the windowed feature on ESP32/S3: it needs `callx8` for ROM calls. Mixing it with call0 objects linked and ran (MEASURED).
- **ESP8266 atomics**: `+forced-atomics` compiles loads and stores of 8 and 32 bits inline with `memw` (MEASURED, `R/xt/fa2.c`). An atomic fetch-and-add **stops the compiler**: `Cannot select: AtomicCmpSwap` (MEASURED, `R/xt/abi.c`). Cause (READ): `XtensaISelLowering.cpp:363-370` declares 32-bit atomics legal, but the patterns need `HasS32C1I` (`XtensaInstrInfo.td:1913`). Fix in the port: do what RISC-V does, that is `AtomicExpansionKind::None` plus `LibCall` to `__sync_*`. Until then no Ada atomic read-modify-write on ESP8266.
- ESP32 and S3 have S32C1I; compare-and-swap is inline.
- `XtensaESP32PSRAMFix.cpp` is in the port. It matters only for programs that use PSRAM on ESP32 revisions before 3. Leave PSRAM out of the first release.
- Compiler support library: Espressif ships builtins for esp32/s2/s3 **windowed only**; the same is true of the GCC toolchain's libgcc (MEASURED by listing). Build compiler-rt builtins ourselves, once per ABI/CPU. MEASURED: 165 of 181 C files from the LLVM tree compile for call0 ESP32 and for ESP8266; the 16 failures are x86 80-bit, complex and OS-dependent files that we do not need.

## 3. ABI: call0 (recommended) against windowed

| | call0 | windowed |
|---|---|---|
| Generated by clang/GNAT-LLVM | yes, whenever feature `windowed` is off | yes, when it is on |
| ESP8266 | the only possibility (`XCHAL_HAVE_WINDOWED 0`, READ core-isa.h) | impossible |
| Voluntary switch | a0, a1, a12-a15: 24 bytes (MEASURED) | spill all live windows first |
| Vectors | level 1-3 and exceptions | also 6 window overflow/underflow vectors |
| Interrupt latency | constant | window spills on top |
| Code size, 165 compiler-rt objects, -Os, `size` text | 45,750 bytes (+6.3 %) | 43,031 bytes |
| Code size, 10 small functions full of calls (`abi.c`) | 474 bytes (+42 %) | 334 bytes |
| ROM functions of ESP32/S3 | only from the start code (below) | direct |
| Espressif's binary libraries (Wi-Fi) | not linkable | linkable, but they need FreeRTOS anyway |

(ESP8266, call0, same 165 objects: 39,532 bytes; not comparable, because it has no FPU and calls helpers.)

Callee-saved registers in call0: a0, a12-a15 (READ `XtensaCallingConv.td:33`). **No FPU register is callee-saved**, so a voluntary switch saves no FPU state. An interrupt frame must save f0-f15, FCR and FSR.

**ROM calls.** ROM code on ESP32 and S3 is windowed. After reset PS.WOE is 1 and VECBASE points to the ROM vectors at 0x40000000, which contain the window handlers. So the start code can call ROM functions with `callx8` (arguments in a10, a11, a12) **before** it clears WOE and sets our VECBASE. MEASURED on both chips for cache and MMU functions. After that point: no ROM calls. Anything needed later (PLL register writes, flash writes) is called early or written in Ada/assembly.

If Wi-Fi ever arrives through ESP-IDF, that is a different, windowed runtime. Decide this knowingly.

## 4. Image format and boot

### 4.1 Header (READ from esptool 5.7.0 and `IDF/bootloader_support/include/esp_app_format.h`; images MEASURED)

ESP32, S3, C3: 24-byte header: magic 0xE9, segment count, SPI mode, speed/size, entry (4 bytes), WP pin 0xEE, 3 drive bytes, chip id (ESP32 0, C3 5, S3 9), revision limits, hash flag. Then segments `{load address, length, data}`; checksum = XOR of the data with seed 0xEF, last byte of a 16-byte block; optional SHA-256.
ESP8266: 8-byte header (magic, count, mode, size/speed, entry), same segments and checksum, no hash.

Flash offset: ESP32 **0x1000**; S3, C3 and ESP8266 **0x0**.

Command used: `esptool --chip <c> elf2image --flash-mode dio --flash-size 4MB -o x.bin x.elf`. esptool is GPL-2; as a tool that is no licence problem. `ada/esp/*` in the web IDE already writes this format in Ada.

### 4.2 Two layouts per chip

**`ram`**: everything in RAM, the ROM loads all of it. Needed for the web IDE's loader and first tests. MEASURED for C3, ESP32, S3.

**`flash`** (default): MEASURED for C3, ESP32 and S3 in QEMU.

```
flash 0x0 or 0x1000   ROM image: vectors, start code, interrupt path, .data   (must end before 0x10000)
flash 0x10000         .flash.text, directly followed by .flash.rodata         (raw bytes, no header)
```

The link addresses fix the mapping: page n of the window = page n of the flash (ESP32 code: window page 0x0D = flash page 1). So nothing is parsed at run time and nothing is patched after linking. Zephyr's `soc/espressif/common/loader.c` (READ) searches the image for its segments instead; that is needed only if the place in flash can change.

Making one file: remove the two flash sections from the ELF with `llvm-objcopy --remove-section`, run `elf2image` on the rest, append the raw flash part at 0x10000. See `R/xt/fl/build.sh`, `R/c3/fl/flash.ld`, `R/flash.py`. The build must **fail** if the ROM image reaches 0x10000.

Alternatives not chosen:
- *Direct boot* (magic 0xaedb041d twice; C3 from revision 0.3, S3; not ESP32): blocked by an eFuse on some parts, called experimental by esp-hal (READ `R/esp-hal/esp-bootloader-direct-boot`).
- *Espressif's second-stage loader*: a foreign binary and a partition table, for no gain without OTA update. A user who wants OTA can add it later.

### 4.3 Flash mapping, register by register

**C3** (MEASURED `R/c3/fl/sb.S`): the code runs from IRAM.
1. `Cache_Disable_ICache` 0x4000051c, keep the result; `Cache_MMU_Init` 0x4000055c.
2. MMU table 0x600C5000 + 4 * ((vaddr & 0x7FFFFF) >> 16) := flash address >> 16. 128 entries of 64 KB; invalid = bit 8. 0x42000000 (code) and 0x3C000000 (data) share entries, so rodata must lie **behind** the code in the page numbering, not at the same offset.
3. EXTMEM_ICACHE_CTRL1 0x600C4004: clear bits 0 and 1 (bus shut).
4. `Cache_Invalidate_ICache_All` 0x400004d8; `Cache_Enable_ICache` 0x40000520 with the kept value.
Addresses: `IDF/esp_rom/esp32c3/ld/esp32c3.rom.ld:300-335`. C3 ROM functions use the normal RISC-V ABI and can be called at any time.

**S3** (MEASURED `R/xt/fl/xproto.S`, CHIP 33), by `callx8`:
1. `Cache_Disable_ICache` 0x4000186c, `Cache_Disable_DCache` 0x40001884.
2. `rom_config_instruction_cache_mode` 0x40001a1c (0x4000, 8, 32); `rom_config_data_cache_mode` 0x40001a28 (0x8000, 8, 32).
3. `Cache_MMU_Init` 0x40001998; entries at 0x600C5000 + 4 * ((vaddr & 0x1FFFFFF) >> 16) (512 entries; invalid = bit 14; bit 15 selects PSRAM).
4. Clear bits 0-1 of DCACHE_CTRL1 0x600C4004 and ICACHE_CTRL1 0x600C4064.
5. Invalidate 0x400016d4 (I) and 0x400016e0 (D); enable 0x40001878 (I) and 0x40001890 (D).
On silicon wait for EXTMEM_CACHE_STATE (0x600C4130) idle before step 1 (READ, esp-hal direct boot; QEMU does not show the need).

**ESP32** (MEASURED `R/xt/fl/xproto.S`, CHIP 32), by `callx8`:
1. `Cache_Read_Disable_rom`(0) 0x40009ab8; `Cache_Flush_rom`(0) 0x40009a14; `mmu_init`(0) 0x400095a4.
2. PRO table 0x3FF10000 + 4*i (READ `dport_reg.h:4274`; invalid = 0x100). Data window 0x3F400000: i = page 0..63. Code window 0x400D0000-0x40400000: i = 64 + ((vaddr & 0x3FFFFF) >> 16), so 0x400D0000 is i = 77.
3. PRO_CACHE_CTRL1 0x3FF00044: clear bit 0 (IRAM0) and bit 4 (DROM0).
4. `Cache_Read_Enable_rom`(0) 0x40009a84.

**ESP8266** (READ `R/teatime-os/src/system/start.c`, MIT, said to run on hardware; not run by me). ROM `Cache_Read_Enable`(odd_even, mb, size) is at 0x40004678, or by registers: CACHE_CTRL 0x3FF0000C (bit 8 enable, bit 0 flush, bit 1 flush done, bits 24-26 block selection), 0x3FF00024 |= 0x18, SPI0_CTRL 0x60000208 bit 17 (arbitration, off during the flush). The first megabyte of flash appears at 0x40200000. teatime places its flash code at 0x40210000 = flash 0x10000, the same scheme as above.

### 4.4 Memory maps

| | IRAM (code) | DRAM (data) | Reserved by the ROM while it loads |
|---|---|---|---|
| C3 | 0x40380100, 256K-256 | same RAM at 0x3FC80100 (offset 0x700000) | stack 0x3FCDC710-0x3FCDE710; ROM data 0x3FCDE710-0x3FCE0000; download buffers from 0x3FCCAE00 |
| S3 | 0x40378000 (after 32K for the ICache) | same RAM at 0x3FC88000 (offset 0x6F0000) | buffers 0x3FCD7E00-0x3FCE9704 (download mode only); stacks to 0x3FCED710; ROM data to 0x3FCF0000 |
| ESP32 | 0x40080000, 128K | 0x3FFB0000-0x3FFE0000; second bank from 0x3FFE8000 | 0x3FFAE000-0x3FFB0000; 0x3FFE0000-0x3FFE0440; 0x3FFE3F20-0x3FFE5230 |
| ESP8266 | 0x40100000, 32K (48K with half the cache) | 0x3FFE8000, 80K | 16K above it (ROM); can be used after start |

Sources: C3 `experiments/esp32c3/support/esp32c3-ram.ld` in the web IDE; S3 and ESP32 `R/zephyr/soc/espressif/{esp32s3,esp32}/memory.h`; ESP8266 `R/ferrOS/esp8266/link.ld` and `R/ESP8266_RTOS_SDK/components/esp8266/ld/esp8266.ld`.

- C3 and S3: one RAM with two addresses. Place `.data` behind `.text` (`ORIGIN(dram) + SIZEOF(.text)`, as in `R/c3/ram.ld`) and assert that they do not overlap. My S3 prototype instead leaves a fixed gap.
- `.bss`, stacks and heap may use ROM buffers after start, but `.data` and `.text` must not: the ROM writes there while loading.
- Xtensa IRAM and flash windows on the code bus allow 32-bit loads only; on ESP8266 this holds for flash as well. **ESP8266 rodata must stay in DRAM.** On ESP32/S3 rodata goes to the data window. Do not copy the LoadStoreError emulation of the RTOS SDK (licence, section 11).
- Sections: LLVM with `-ffunction-sections` emits `.literal.<name>` and `.text.<name>` (MEASURED). `l32r` reaches 256 KB backwards, so write `*(.literal .literal.* .text .text.*)` in **one** pattern, which keeps each literal beside its function. Assembly with `.literal_position` in section `x` gives `x.literal`.
- `/DISCARD/ .eh_frame` only in light and light-tasking. The embedded profile keeps `.eh_frame` in flash with `.eh_frame_hdr` (issue #38). Whether the Xtensa back end writes usable call0 unwind tables is **not tested**; do so before promising the embedded profile.

## 5. Start sequence (common order)

Assembly, in RAM. File `start-<chip>.S`, about 150 lines.

1. Mask interrupts (C3 `csrci mstatus,8`; Xtensa `rsil a2,15`), set the stack to `__stack_end`.
2. ESP32/S3: ROM calls for the cache, section 4.3 (WOE still on).
3. Xtensa: PS := 0x2F (UM, INTLEVEL 15, WOE off, EXCM off), `rsync`; WINDOWBASE := 0, WINDOWSTART := 1; INTENABLE := 0; VECBASE := `_vectors`; CPENABLE := 1 (FPU) on ESP32/S3.
   C3: `gp`; mtvec := table + 1 (vectored).
4. Watchdogs, section 6.
5. Second core parked, section 6.
6. Clear `.bss` (`.data` is already in place).
7. Clocks, section 7 (Ada, `Initialize_Board`; stack is in RAM).
8. Memory barrier, then `main` of the binder (light) or `__gnat_initialize_...` as in the other runtimes.

`R/xt/xproto.S`, `R/xt/fl/xproto.S`, `R/c3/start.S`, `R/c3/fl/sb.S` contain steps 1-6 in working form (written by me for this plan, no third-party code).

## 6. Watchdogs and second core

"Off" means: write the key, clear the **whole** config register (the flash-boot bit alone keeps it running), write 0 to the key register. Key 0x50D83AA1; super-watchdog key 0x8F1D312A. Source: `IDF/soc/<chip>/register/soc/{timer_group,rtc_cntl}_reg.h`, `reg_base.h`.

| | TIMG0 WDT | RTC WDT | Super watchdog |
|---|---|---|---|
| C3 | protect 0x6001F064, config 0x6001F048 | 0x600080A8, 0x60008090 | protect 0x600080B0, conf 0x600080AC bit 31 (auto-feed) |
| S3 | same addresses | 0x600080B0, 0x60008098 | 0x600080B8, 0x600080B4 bit 31 |
| ESP32 | 0x3FF5F064, 0x3FF5F048 | 0x3FF480A4, 0x3FF4808C | none |
| ESP8266 | 0x60000900: clear bit 0. Feed: 0x60000914 := 0x73 | - | - |

TIMG1's watchdog should be off after reset (INFERRED: the ESP-IDF bootloader handles only RTC and TIMG0); switching it off as well costs three writes. QEMU does not prove any of this: a forgotten watchdog shows only on a board, as a reset after some seconds. The board test therefore runs for at least 60 s.

Second core:
- ESP32: APPCPU_CTRL_B (0x3FF00030) bit 0 = clock enable. After reset the APP CPU is stopped; write 0 explicitly. RTC stall: OPTIONS0 0x3FF48000 bits 0-1 := 2 and SW_CPU_STALL 0x3FF480AC bits 20-25 := 0x21 (READ `IDF/hal/esp32/include/hal/cpu_utility_ll.h:41-50`).
- S3: SYSTEM_CORE_1_CONTROL_0 (0x600C0000): run stall bit 0, clock gate bit 1, reset bit 2 (READ `system_reg.h:18-30`); leave the clock off.
- `Max_Number_Of_CPUs := 1`; `s-bbsumu__generic.adb` as in the other runtimes. The second core stays parked for good; no SMP.

With one core, the ESP32 errata about parallel DPORT access and the cache live lock WDT-3.15 (revisions 3.0/3.1) do not apply (READ `R/esp-hal/esp-hal/src/soc/esp32/cache_livelock.rs`: needs both cores). INFERRED from that text; it is a strong reason not to start core 1.

## 7. Clocks

The image also works without PLL: C3 and S3 run on XTAL (or a ROM default) and the SYSTIMER stays at 16 MHz. **Do the PLL as a separate step, after boards confirm the rest**, with config variable `CPU_Frequency`. The time base must not depend on it.

After ROM boot, flash runs at XTAL-derived speed; the header asks for 40 MHz DIO. When the PLL is on, APB is 80 MHz. Keep 40 MHz DIO, so that no dummy-cycle tuning is needed (READ `bootloader_flash_config_esp32.c`, `bootloader_flash_dummy_config`; that 40 MHz needs no change is INFERRED).

PLL registers sit on an internal I2C bus; write them with ROM `rom_i2c_writeReg(block, host, reg, value)`: ESP32 0x400041a4, S3 0x40005d60, C3 0x4000195c, ESP8266 0x400072d8. On ESP32/S3 this call must happen in the start code (section 3).

**ESP32 -> 240 MHz, XTAL 40 MHz** (READ `IDF/hal/esp32/include/hal/clk_tree_ll.h`, `esp_hw_support/port/esp32/rtc_clk.c`)
1. RTC_CNTL_REG 0x3FF4807C, field DIG_DBIAS_WAK (from bit 11) := 1V25 for 240 MHz (minus an eFuse correction, `efuse_ll_get_vol_level_hp_inv`); wait 3 us.
2. OPTIONS0 0x3FF48000: clear bits 6, 8, 10.
3. Block 0x66, host 4: reg 0 := 0x18, 1 := 0x20, 4 := 0x9A, 10 := 0, 12 := 0. 480 MHz: 11 := 0xC3, 9 := 0x74, 2 := 0, 3 := 28, 5 := 0xC6 (bw 3, dcur 6). For 320 MHz (80/160 MHz CPU): 11 := 0x43, 9 := 0x84, 3 := 32.
4. Wait 80 us. CPU_PER_CONF 0x3FF0003C := 2 (0 = 80, 1 = 160). CLK_CONF 0x3FF48070 bits 27-28 := 1 (PLL).
5. APB goes from 40 to 80 MHz: set the LACT divider again.
Boards with 26 MHz crystals exist. Make the crystal a board parameter; do not detect it in the first release. Some ESP32 parts are rated for 160 MHz only (eFuse; the ESP-IDF bootloader refuses to start): default 160 MHz.

**C3 -> 160 MHz**: OPTIONS0 0x60008000 clear the three force-PD bits; I2C_MST_ANA_CONF0 0x6000E040: clear bit 2, set bit 3 (start calibration); block 0x66: MODE_HF (reg 4) := 0x6B, reg 2 := 0x50, reg 3 := 8, DR1 and DR3 := 0, reg 6 := dcur 3 with DHREF 2 at bit 4 and DLREF 1 at bit 6, VCO_DBIAS (reg 9, bits 0-1) := 2; wait for bit 24; wait 10 us; stop calibration (clear bit 3, set bit 2). CPU_PER_CONF 0x600C0008: PLL_FREQ_SEL 1, CPUPERIOD_SEL 1; SYSCLK_CONF 0x600C0058: SOC_CLK_SEL 1. Revisions below 0.3 also need the two analogue writes of `bootloader_hardware_init` (I2C_ULP, I2C_BIAS).

**S3 -> 160 or 240 MHz**: same analogue sequence with DHREF 3 and VCO_DBIAS 3; CPU_PER_CONF 0x600C0010, SYSCLK_CONF 0x600C0060. For 240 MHz raise the core voltage from **eFuse calibration values** first. Offer 160 MHz in the first release; 240 MHz later.

**ESP8266**: ROM starts at 52 MHz with a 26 MHz crystal. 80 MHz: `rom_i2c_writeReg`(103,4,1,0x88) and (103,4,2,0x91). 160 MHz: DPORT 0x3FF00014 bit 0 (READ ferrOS `boot.rs`, `eagle_soc.h:141`); the time base (CCOUNT) then doubles: use a constant of the configuration. teatime uses (0xC8, 0x91) for 160 MHz instead; prefer the documented DPORT bit.

## 8. Interrupts

### 8.1 Common design (INFERRED, proposed)

`Interrupt_ID` in `Ada.Interrupts.Names` = **peripheral source number + 1** (ID 0 stays free), not the CPU line. The runtime uses **one CPU line per Ada priority** and routes each attached source to the line of its priority. The handler reads the source status registers, masks them with "attached at this level", and calls the wrapper once per pending source, lowest number first. All sources are used level-triggered; the handler must clear the peripheral.

Why: names stay equal to the Espressif documentation, no scarce lines are given out, and a source with a wrong priority is impossible.

| | Lines used | Ada interrupt priorities | Status registers | Sources |
|---|---|---|---|---|
| C3 | line n = priority n, 1..15 | 15 | 0x600C20F8, 0x600C20FC | 62 |
| S3 | 17 (level 1), 19 (level 2), 23 (level 3) | 3 | 0x600C218C, 190, 194, 198 | 99 |
| ESP32 | 17, 19, 23 | 3 | 0x3FF000EC, F0, F4 | 69 |
| ESP8266 | fixed: 1 SLC, 2 SPI, 4 GPIO, 5 UART, 6 CCOMPARE0, 7 software, 8 WDT, 9 FRC1, 10 FRC2 | 1 | INTERRUPT register | 14 |

(Source counts = `ETS_MAX_INTR_SOURCE`, evaluated from the three `interrupts.h`. The ESP32 enumeration has gaps, so do not number its names by position. ESP8266: `rom/ets_sys.h:38-46`; FRC2 = 10 from `R/etree-esp8266/hw/xtensa/esp8266/esp8266.c:256`.)

Lines 17, 19 and 23 are external level-triggered lines of levels 1, 2 and 3 on both LX6 and LX7 (READ `core-isa.h`, both chips have the same table). Line 23 was used successfully on both chips (MEASURED); 17 and 19 were not. CPU-internal lines: 6 (CCOMPARE0, level 1), 15 (level 3), 16 (level 5), 7 (software, level 1), 29 (software, level 3).

Levels 4, 5 and NMI are above EXCM level 3. Ada handlers never run there. Leave the vectors as stop loops that record the cause.

### 8.2 C3

- Map: 0x600C2000 + 4 * source := line. SYSTIMER target 0 = source 37 (+0x94); FROM_CPU_0 = source 50 (+0xC8).
- ENABLE +0x104, TYPE +0x108 (0 = level), CLEAR +0x10C, priority of line n +0x114 + 4n, THRESH +0x194. A line is taken if its priority >= threshold.
- `Enable_Interrupts (Level)`: THRESH := Level + 1 in hardware priorities; for level 15 leave `mstatus.MIE` off instead, because THRESH has no value 16 (this is also the bb-runtimes rule for `Interrupt_Priority'Last`). Then **read THRESH back** before MIE is set, so that the write has arrived (INFERRED).
- mtvec must be vectored and the table 256-byte aligned; 32 entries, all `j trap_entry`, uncompressed (`.option norvc`) (MEASURED).
- mcause bit 31 with code 1..31 = CPU line. The bb-runtimes handler treats codes 3, 7 and 11 specially and must be replaced: `BBR/src/shared/s-bbcpsp__riscv.adb`.
- There is no `mie`, no CLINT and no PLIC in the sense of bb-runtimes (READ; QEMU shows a `mie`, which means nothing for the chip).

### 8.3 Xtensa vectors

ESP32 and S3, table aligned to 1024 bytes (READ `core-isa.h`, used in `R/xt/xproto.S`): level 2 0x180, level 3 0x1C0, level 4 0x200, level 5 0x240, debug 0x280, NMI 0x2C0, kernel 0x300, user 0x340, double 0x3C0. Offsets 0x000-0x17F are the window vectors: with call0 fill them with a stop loop.

ESP8266, aligned to 256 bytes: debug 0x10, NMI 0x20, kernel 0x30, user 0x50, double 0x70.

Level 1 interrupts arrive at the kernel/user vector with EXCCAUSE 4. Levels 2 and 3 have their own vector, EPCn/EPSn and `rfi n`. Each vector: `wsr a0, excsaveN; j _lvlN`.

Masking: `Disable_Interrupts` = `rsil 3` on ESP32/S3 (levels 4+ are not used by Ada, but keep debug alive), `rsil 1` on ESP8266 **plus NMI unused**. `Enable_Interrupts (Level)`: `wsr ps` with INTLEVEL = 0..3, `rsync`.

FROM_CPU software interrupts (ESP32 0x3FF000DC, source 24; S3 0x600C0030, source 79; C3 0x600C0028, source 50) are useful for tests of nesting.

## 9. Time and alarm

| Chip | Clock | Frequency | Alarm |
|---|---|---|---|
| C3, S3 | SYSTIMER unit 0, 52 bit | 16 MHz, independent of the CPU clock | target 0, one-shot |
| ESP32 | TIMG0 **LACT**, 64 bit | APB / divider; use 2 MHz as ESP-IDF does | LACT alarm |
| ESP8266 | CCOUNT, 32 bit, extended to 64 in software | CPU clock, 80 MHz | CCOMPARE0, interrupt 6 |

LACT leaves all four general timers to the user. CCOUNT on ESP32/S3 stays free for measuring.

**SYSTIMER** (base 0x60023000, same layout on both; MEASURED on both in QEMU).
Read: OP (+4) := bit 30; wait for bit 29; read HI (+0x40), LO (+0x44), HI again until equal.
Set: TARGET0_CONF (+0x34) := 0; TARGET0_HI (+0x1C), LO (+0x20); COMP0_LOAD (+0x50) := 1; CONF (+0) |= bit 24.
Interrupt: INT_ENA (+0x64) bit 0; clear by INT_CLR (+0x6C) := 1.
A target in the past fires at once: READ `SOC_SYSTIMER_ALARM_MISS_COMPENSATE` in `soc_caps.h` of both chips; MEASURED on the S3 machine with a 50 us period while the host was thousands of ticks late.

**LACT** (base 0x3FF5F000; MEASURED). CONFIG +0x70: divider from bit 13; bit 31 enable, bit 30 count up, bit 11 level interrupt, bit 10 alarm. LO/HI +0x78/+0x7C after UPDATE (+0x80) := 1. ALARM LO/HI +0x84/+0x88; LOAD LO/HI/go +0x8C/+0x90/+0x94; INT_ENA +0x98, INT_ST +0xA0, INT_CLR +0xA4, all bit 3. Interrupt map: 0x3FF00148 (source 17).
After UPDATE there is no ready flag: poll LO until it changes, at most `divider` times, then read HI and LO until LO is stable (READ `IDF/esp_timer/src/esp_timer_impl_lac.c`).
QEMU runs APB at 40 MHz after ROM boot: divider 20 gave 2 MHz (MEASURED: 100 ticks/s with 20,000 counts).

**Trap found on a board, not in QEMU: an alarm too far ahead comes at once** on LACT. GNARL sets `Time'Last` when nothing has to be woken up. The chip raises the interrupt for it immediately, again and again, and the program never goes on. An alarm of less than 2**62 ticks does not do that. QEMU has the opposite limit: it calculates with nanoseconds in 64 bits, so an alarm from about 2**54 ticks on, but not one near 2**64, comes at once there. `Set` limits it to 2**50 ticks from now, 17 years. SYSTIMER compares differently: the manual of the ESP32-C3 (table 10.4-2) has it wait for such a value. No board has shown that yet.

**Trap found by measurement: an alarm in the past is lost** on LACT and on CCOMPARE. My first ESP32 program stopped after 53 ticks, my first LX106 program after 2, both when the host was more than one period late. `Set_Alarm` must therefore, on ESP32 and ESP8266, check after writing:
- LACT: read the clock; if it is past the alarm and INT_ST bit 3 is clear, set the alarm to now + offset, double the offset, repeat. Start at 4 counts. (My first version added the lateness to the offset and stalled; do not do that.) With a 50 us period: 92,477 ticks, 11,783 re-arms, no stall.
- CCOMPARE: if the target is reached, raise software interrupt 7 (`wsr intset`) and let it share the alarm handler; clear it with `intclear`. 50,391 ticks, 18,541 re-arms, no stall.
QEMU's timing is not the chip's; the *logic* is what was tested.

**ESP8266 64-bit extension**: CCOUNT wraps every 53.7 s at 80 MHz (26.8 s at 160 MHz). Keep (high, last) and detect the wrap on each read, with interrupts masked. An alarm must happen at least every 2^31 cycles even if no task waits: limit the alarm distance to 2^31 - 1. bb-runtimes does something similar with `Max_Timer_Interval` on short timers.
This read-and-extend function and the re-arm decision are good SPARK targets.

## 10. Context switch and interrupt frame

### 10.1 Voluntary (Xtensa call0; MEASURED, `ctx_switch` in `R/xt/xproto.S`)

Save a0, a1, a12-a15 in the context buffer (24 bytes), store the new thread in `running_thread`, load, `ret`. Millions of switches between two contexts with FPU checks in one of them, under a running timer interrupt: no wrong result on ESP32 and S3. The test had one FPU user only; a test with two is still needed.

`Context_Buffer`: a0, a1, a12, a13, a14, a15 as six 32-bit words. `Initialize_Context`: a0 := `__gnat_start_thread`; a1 := stack top aligned to 16; a12 := entry point; a13 := argument. `__gnat_start_thread`: enable interrupts at the task's level, `mov a2, a13`, `callx0 a12`.

PS is not in the buffer: as in bb-runtimes, a switch always happens with interrupts disabled, and the caller restores the level.

### 10.2 Interrupt entry

One frame on the interrupted task's stack, then change to the interrupt stack, call `__gnat_trap_handler`, return to the task's stack, ask `__gnat_context_switch_needed`, perhaps `__gnat_context_switch`, restore. This is the bb-runtimes RISC-V order (`BBR/src/riscv/src/trap_handler.S`). My prototype has entry, frame and exit; it **lacks** the stack change and the pre-emptive switch.

Frame ESP32/S3, 256 bytes incl. reserve (prototype layout): a0, a2-a15 at 0..60 (word 4 free for a1), EPC 64, PS 68, SAR 72, LBEG 76, LEND 80, LCOUNT 84, SCOMPARE1 88, BR 92, FCR 96, FSR 100, f0-f15 104-164. Still to add:
- MAC16 ACCLO/ACCHI/M0-M3 (both chips) if the compiler can emit MAC16; otherwise switch the feature off (feature name in `XtensaFeatures.td`) and document it.
- ESP32: F64R_LO, F64R_HI, F64S if DFP acceleration stays on; or switch the feature off. Recommended: off.
- THREADPTR only if used for TLS (not planned).
- S3: the 128-bit SIMD registers q0-q7 are **not** saved. Compile without auto-use and document that only one task may use them.
Reference: `R/esp-hal/xtensa-lx-rt/src/exception/asm.rs` (Apache-2.0 OR MIT).

Frame ESP8266: a0, a2-a15, EPC1, PS, SAR = 18 words, 80 bytes with alignment (same as ferrOS `context.rs`).

Rules learned:
- Set LCOUNT := 0 after saving it. Otherwise the handler can jump back inside a hardware loop.
- Clear PS.EXCM (it blocks loops and turns any fault into a double exception), but keep INTLEVEL at the handler's level.
- Before `rfe`, PS must have EXCM set again; restoring the saved PS does this for level 1.
- For levels 2 and 3 restore EPCn and EPSn, not EPC1/PS. Nested levels need every EPC/EPS saved in the frame **before** higher levels are opened.
- `addi` reaches +-128: a 256-byte frame needs several, or `movi`/`add`.

FPU: save always in the first version. Lazy saving through CPENABLE (coprocessor-disabled exception, EXCCAUSE 32) is a later optimisation, about 18 loads and 18 stores per interrupt.

### 10.3 C3

`BBR/src/shared/s-bbcppr__riscv.adb`, `s-bbcppr__new.ads`, `BBR/src/riscv/src/{context_switch.S,trap_handler.S,riscv_def.h}` can be used with XLEN 32 and no FPU. ada-machine's `rts-spikes/rts_core_riscv64` holds the corrected copies; its FPU fix (commit 6e7e4f3) does not matter here. bb-runtimes calls its only RV32 tasking target (HiFive1) "not stable" (READ `targets/riscv/__init__.py`), so test the RV32 path thoroughly.

### 10.4 Idle

C3 `wfi`; Xtensa `waiti 0`. `waiti` sets INTLEVEL itself: in `Power_Down` call it with 0 only when interrupts are to be open, and restore the level afterwards. Both keep SYSTIMER, LACT and CCOUNT running (INFERRED; the prototypes spin instead).

## 11. Files to write

Generic Xtensa core (new crate-style folder beside `rts_core_riscv64`, for example `rts_core_xtensa`):

| File | Content |
|---|---|
| `s-bbcppr.adb`, `s-bbcppr.ads` | primitives, section 10; spec unchanged from bb-runtimes `__new` |
| `s-bbcpsp.ads/.adb` | `Context_Buffer`, exception hooks, `Initialize_CPU` |
| `context_switch.S`, `trap_handler.S`, `vectors-lx6-lx7.S`, `vectors-lx106.S` | sections 8.3, 10 |
| `s-atomic-rmw` helpers (`__sync_*`) | ESP8266 only; the C3 has its own in the RISC-V core |

Per chip (thin board layer): `start-<chip>.S`, `<chip>-ram.ld`, `<chip>-flash.ld`, `s-bbbopa.ads` (clock, sizes), `s-bbpara.ads` (`Interrupt_Range`, stacks), `s-bbbosu.adb` (section 8, INTMTX), `s-bbsuti-systimer.adb` (C3, S3), `s-bbsuti-lact.adb`, `s-bbsuti-ccount.adb`, `s-bbsumu.adb` (generic), `a-intnam.ads`, `system.ads`, private register copies (README section 10: no dependence on a PAC), `runtime.xml`, console over `Console_FIFO` as in all other runtimes.

`system.ads`:
- C3: from `BBR/src/system/system-xi-riscv*.ads`; `Interrupt_Priority` 241 .. 255 (15 levels).
- ESP32, S3: `Priority` .. 252, `Interrupt_Priority` 253 .. 255 (3 levels).
- ESP8266: one level; pattern `system-xi-riscv-one-irq-prio-*.ads` in the same folder.
- All little-endian; `Support_Atomic_Primitives`: 32 bit; False for read-modify-write on ESP8266 until the compiler is fixed.

`a-intnam.ads`: names from `IDF/soc/<chip>/include/soc/interrupts.h` (Apache-2.0). godunko's `a-intnam__esp32*.ads` are a cross-check only.

Common gnarl sources (`s-bbinte`, `s-bbtime`, `s-bbthre`, `s-taprop`, ...) are not in bb-runtimes nor in the FSF GCC tree; they exist in the installed AdaCore/FSF toolchains, e.g. `<build>/tc/riscv/riscv64-elf/lib/gnat/light-tasking-polarfiresoc/gnarl`. They must be committed with their origin (issue #42).

Profiles:

| | light | light-tasking | embedded |
|---|---|---|---|
| C3 (400K RAM) | yes | yes | yes, if exception tables work |
| S3, ESP32 | yes | yes | after an Xtensa unwind test |
| ESP8266 (80K data, 32K code RAM) | yes | yes, interrupt stack 2K, code from flash | not in the first release |

SPARK (what can be proved without hardware): 64-bit clock extension, re-arm decision, frequency arithmetic, flash-window page arithmetic, source-to-line routing table (each source on at most one line, line level = priority), console FIFO. Register access and assembly stay `SPARK_Mode => Off` behind contracts.

## 12. Tests

Harness: `R/qrun.py` (MEASURED on all machines): starts QEMU, waits, reads symbols by name over QMP `human-monitor-command`, prints and quits. Example:

```
python3 -I R/qrun.py <build>/tc/qemu-esp-xtensa/bin/qemu-system-xtensa esp32s3 x.flash 3 x.elf llvm-nm console:32:c ticks:1:wd
```

- GDB stub, C3: memory and registers read back with `<build>/tc/riscv/bin/riscv64-elf-gdb` (MEASURED).
- GDB stub, ESP32: the FSF `xtensa-esp32-elf-gdb` in `R/tcx` **fails**: "Remote 'g' packet reply is too long". Use QMP. Espressif's own GDB may fit; not tried.
- QEMU: Espressif 9.2.2 (esp_develop_9.2.2_20250817). It loads the real mask ROM, so the image format is really checked.
- ESP8266: `-M sim -cpu lx106 -m 128M -device loader,file=x.elf,cpu-num=0` in the same Xtensa binary. RAM exists at 0x40100000 and 0x3FFE8000. It checks core, vectors, CCOMPARE and scheduler, but has **no** ROM boot, cache, watchdog, GPIO or FRC timers. `-icount shift=4,align=off,sleep=off` makes it deterministic (worst lateness 41 cycles instead of 329,958).
- Full ESP8266 machine: only `electronicstree/etree-esp8266` was found (QEMU 11.1.3 fork, GPL-2, commit ea86120). I compared it with pristine 11.1.3: only the ESP8266 machine, its build entries and one harmless line in `scripts/symlink-install-tree.py` differ. Building it was refused by the permission check of this environment; **it needs the user's approval**. I have not run it.

What QEMU cannot show: forgotten watchdogs, clock and reset bits, PLL, flash timing, cache idle waits, real latencies, silicon errata. Label the runtimes "tested in simulator" until a board has run the images.

Test list per chip (each reads its result from RAM):
1. `light`, RAM image and flash image: console text, `.data`, `.bss`, a constant from rodata.
2. Tick at 10 ms and at 50 us for 60 s; lateness; no stall (this found the lost alarm).
3. Two tasks and a protected object; pre-emption by a higher priority; `delay until`.
4. Two tasks with FPU state, pre-empted by the tick; all registers checked (ESP32, S3).
5. Nested interrupts through FROM_CPU software interrupts at each level.
6. A hardware loop interrupted by the tick (ESP32, S3): checks LCOUNT handling.
7. Fault: load from address 0 reaches the Last_Chance_Handler and its text reaches the FIFO.
8. Clock extension: preset the high word and run over the wrap (ESP8266, SPARK plus sim).
9. Board only: 60 s without reset; tick frequency against a wall clock; LED.

Existing commands, C3 (MEASURED): see `R/c3` (`proto.adb`, `start.S`, `ram.ld`) and `R/c3/fl`.

## 13. Fixes and knowledge to take

| From | What |
|---|---|
| esp-idf (Apache-2.0) | re-arm loop and update poll of LACT; SYSTIMER read; PLL sequences; C3 revision fix; S3 cache mode calls; `interrupts.h` |
| esp-hal, xtensa-lx-rt (Apache-2.0 OR MIT) | list of registers in the exception frame; cache idle wait on S3; errata notes |
| zephyr (Apache-2.0) | loading only RAM segments by ROM and mapping the flash oneself; `memory.h` limits |
| ferrOS (MIT) | LX106 frame, vector offsets, clock values, `-M sim -cpu lx106` test method |
| teatime-os (MIT) | ESP8266 flash cache sequence by registers; watchdog register use |
| bb-runtimes (GPL-3 with runtime exception) | RISC-V core files, one-priority `system.ads` |
| web IDE, this organisation | C3 linker layout, Ada image writer |

Do **not** copy:
- `R/ESP8266_RTOS_SDK/components/freertos/port/esp8266/xtensa_vectors.S`: its header says "confidential proprietary information of Tensilica".
- `osito-k`, `light_xtensa_esp`: no licence stated.
- godunko's `espidf_gnat_runtime`: needs ESP-IDF; for comparison only.
- mdk (MIT): nothing needed that ESP-IDF does not document better. Its C3 `soc_init` calls ROM `ets_update_cpu_frequency` (0x40000588), which is only a variable for delays.

## 14. Steps

1. C3 `light` in both layouts, from `R/c3`. Then `light-tasking` with SYSTIMER and INTMTX. Then `embedded`.
2. As soon as llvm-gcc with Xtensa exists: compile `R/xt/xmain.c`'s logic in Ada; check `-mno-windowed` first (`llvm-objdump --mcpu=esp32`: no `entry`, no `retw`).
3. Fix `forced-atomics` for LX106 in the LLVM port (section 2).
4. Xtensa core with LX106 first in `-M sim` (smallest frame, one level), then ESP32-S3, then ESP32.
5. PLL and board images for the user, one image per open question: watchdog 60 s, PLL, second core.
6. Unwind tables for call0; then decide on the embedded profile for Xtensa.

## 15. Open points

- Unwinding on Xtensa call0 (embedded profile).
- `-mno-windowed` through llvm-gcc; code quality with `Restrictions (No_Elaboration_Code)`.
- Switching off MAC16 and the ESP32 double accelerator by `-mno-<feature>` (section 10.2) is not tried.
- C3/S3 USB-Serial-JTAG: a board without a UART chip resets through it; does not affect the runtime.
- ESP8266: that the flash part at 0x10000 maps to 0x40210000 with our image, on a real ROM.
