# spike3_esp_board

The real ESP32-C3 build of `spike3_esp` (BME280 over SPI with GDMA, under a
tasking runtime): an **ESP-IDF 6.x project** whose Ada part is an Alire crate
built on [`espidf_gnat_runtime`](https://github.com/godunko/espidf_gnat_runtime)
(Jorvik on ESP-IDF/FreeRTOS). Modelled on
[`godunko/esp32c3_template`](https://github.com/godunko/esp32c3_template). The
sources are the host crate's (`../spike3_esp/src`, nothing copied); the host
crate stays the native stand-in built by `make all`. TODO.md #15, README
Appendix C.

## Build

Needs an ESP-IDF 6.x environment (`idf.py` on `PATH`; verified with v6.1.0,
`. $IDF_PATH/export.sh`), `git`, and Alire (it fetches `gnat_riscv64_elf` 16.1.0
and a native GNAT 16 for the runtime generator).

    make -C .. cross-esp32c3        # build/spike3_esp.elf, build/merged-binary.bin
    make -C .. cross-test-esp32c3   # same in test mode: build/test/...

`cross-test-esp32c3` is the `ADA_MACHINE_TEST_MODE=on` variant (verdict line
`ADA-MACHINE-TEST: PASS|FAIL <code>`, see `../test_support`). Both targets run
`fetch-crates.sh` (clones the three pinned upstream sources into `crates/`),
build `a0b-runtime` once, then `idf.py ... build merge-bin`. `merged-binary.bin`
(bootloader + partition table + app at flash offset 0) is what the Wokwi
simulation loads (`../sim/esp32c3`). Locally without a system IDF the build was
done from a Nix shell (IDF v6.1 source from `nixpkgs-esp-dev`'s derivation, tools
and Python environment from IDF's own `install.sh`); CI uses Espressif's
`espressif/idf:v6.1` container.

## Layout (TODO #15 check 5)

| Path | What |
|---|---|
| `CMakeLists.txt`, `sdkconfig.defaults` | the IDF project (target esp32c3) |
| `main/CMakeLists.txt` | `ExternalProject` running `alr build` on this crate; links `.objs/app_main.o` into the image. `ADA_MACHINE_TEST_MODE=on` via `idf.py -B build/test -DADA_MACHINE_TEST_MODE=on` |
| `main/dma_scratch.c` | reserves the DMA scratch range from the IDF heap (check 2 below) |
| `alire.toml`, `spike3_esp_board.gpr` | the Alire crate: the host sources + `platform_idf/`, `Runtime ("Ada")` = the generated `runtime/`, `-Wl,-r` relocatable link, binder `-Mapp_main` (IDF calls `app_main`) |
| `platform_idf/` | the target twin of `../spike3_esp/platform_host/`: `Platform.Initialize` and the attached interrupt handler |
| `runtime-esp32c3.json`, `runtime-src/` | the runtime description and two local runtime fixes, below |
| `fetch-crates.sh` | pinned fetch of `a0b-tools`, `espidf_gnat_runtime`, `bb-runtimes` (the commits the template pins) |
| `ravenscar.adc` | `pragma Profile (Ravenscar)` without the host's `Sequential` elaboration policy, below |

`crates/`, `runtime/`, `.objs/`, `build/`, `sdkconfig*` are generated and
ignored.

## The checks of TODO #15 Step 1

**(1) UART0 ownership.** UART0 is the IDF console and stays the log/verdict
channel: the application writes the 7-byte records and the verdict line into
UART0's TX FIFO (`ESP32C3.UART0.Put_Frame`) and does **not** call
`ESP32C3.UART0.Enable`. The ROM and IDF already run it at 115200 8N1 (their
clock source need not be the 80 MHz APB the HAL assumes, so re-programming the
divider could break the baud rate), and it is the UART a devkit's USB bridge, QEMU
and Wokwi's serial capture show. IDF's own console output and the application
interleave on it (boot text before `app_main`; `sdkconfig.defaults` lowers the log
level to warnings); `tools/decode_log.py` skips the text as stray bytes. UART1
would need pin routing and a second capture path for no gain. The drawback: nothing
arbitrates concurrent writers, so the application must not log while IDF code does
(nothing in this spike does).

**(2) SPI2/GDMA clocks.** IDF's startup gates the clocks of peripherals it does
not use, so SPI2 and the GDMA are off. Chosen: documented registers, in the HAL
(`ESP32C3.Clocks.Enable_SPI2/_GDMA`: SYSTEM clock gate + reset pulse, SPI2's own
`SPI_CLK_GATE`), not IDF calls: the IDF clock-enable macros are `static inline`
functions over private headers (only reachable through C), and the HAL then also
works for a bare-metal runtime. Cost: a read-modify-write on shared SYSTEM
registers that IDF's drivers guard with a spinlock the application cannot take, so
`Platform.Initialize` must run once at start-up before other tasks (documented in
`esp32c3-clocks.ads`). Beyond clocks the HAL lacked what the datasheet and IDF's
`spi_ll`/`gdma_ll` require, added the same way (see "HAL changes" below): IOMUX
routing of SCLK/MOSI/MISO, GDMA channel 0 reset and peripheral select (reset value 63
= none), the DMA-done interrupt enable, the shadow-register `SPI_CMD.UPDATE`, and a DMA
scratch area that does not sit in IRAM code. **None of it ran against a model of the
SPI/GDMA yet**: QEMU has no GPSPI and the Wokwi run needs the token.

**(3) `Ada.Real_Time` / `delay until`.** The runtime builds the clock and delays on
FreeRTOS ticks: `Monotonic_Clock` = `xTaskGetTickCount`, `delay until` =
`xSemaphoreTake(.., ticks)` with the delay rounded up to whole ticks. Resolution is
therefore the tick: the IDF default `CONFIG_FREERTOS_HZ` is 100 (10 ms, `Delay_Us`
granularity 10 ms and a 1 ms SPI polling period meaningless), so
`sdkconfig.defaults` sets 1000 Hz (1 ms; any `Delay_Us (n > 0)` takes one to two
ticks). `Ada.Real_Time.Time_Unit` is nominally 1 us (`Ticks_Per_Second` 1_000_000),
the clock is not that fine. Two defects of the pinned runtime had to be fixed
locally; neither is in this repo's code:
- `Ada.Real_Time.Delays` (what `delay until <Real_Time.Time>` compiles to) is missing,
  so `machine_tasking` did not compile. `runtime-src/a-retide.adb` supplies the body
  (spec: bb-runtimes'), registered in `runtime-esp32c3.json`.
- `Ada.Real_Time.Clock` counted **whole seconds in units of microseconds**:
  bb-runtimes' `a-reatim.adb` converts `STPO.Monotonic_Clock` straight to `Time`,
  but this runtime's `Monotonic_Clock` returns a `Duration`. Every
  `delay until Clock + Milliseconds (n)` then waited n * 1000 s; found in QEMU (the
  first `Exchange` never timed out). `runtime-src/a-reatim-clock.patch`, applied by
  `fetch-crates.sh`, fixes `Clock`. Both are candidates for upstream.

**(4) Architecture implications (L0 = Jorvik on an RTOS framework).** Findings for
the user's decision, no decision taken here:
- The runtime installs the application's interrupt handlers through
  `esp_intr_alloc`: `Attach_Handler` works (`Platform`'s `DMA_IRQ` is attached to
  `SPI2_Interrupt`, the symbol is in the image) and D5 "the application attaches"
  holds, but the interrupt matrix and the CPU interrupt lines belong to IDF.
  Ada interrupt priorities map to IDF interrupt levels (`System.ESPIDF.To_Flags`:
  the 7 `Interrupt_Priority` values -> levels 1..6 and NMI), task priorities to
  FreeRTOS priorities (25 values), so both ranges are dictated by IDF.
- `pragma Partition_Elaboration_Policy (Sequential)`, in the host crate's
  `ravenscar.adc`, makes the runtime skip installing attached handlers for good
  (`Install_Restricted_Handlers`, `s-interr__espidf.adb`): they are only installed
  when the policy is not `Sequential`, and there is no later installation point. The
  board therefore uses its own `ravenscar.adc` without it.
- The ceiling check (`Write_Lock`) compares the interrupted task's priority, not
  the interrupt's. The chain `DMA_IRQ` -> `Board.DMA_Handler` -> `machine_tasking`'s
  `Completion` has default ceilings below the interrupt priority, formally a
  ceiling violation (GNATprove reports it for `Completion` as soon as
  `Board.DMA_Handler` is given an interrupt priority); the runtime does not notice.
  The fix is an `Interrupt_Priority` on `Completion` in `machine_tasking`, a
  library change not made here.
- IDF owns the console, clocks, tick, heap and the boot flow (ROM -> bootloader ->
  IDF startup -> `app_main`); the Ada code is one FreeRTOS task. D11 excludes full
  OSes, not RTOSes, but D5/D6/§10.3 (who owns interrupts, clocks, the console sink)
  now describe a shared ownership, and a port to this L0 is in practice an
  "ESP-IDF + Ada" project, not a bare-metal one. Test-mode `Spike_Halt` is therefore
  a task suspend (`test_support/halt_idf`), not interrupts-off + `wfi`, which the
  interrupt watchdog would turn into a reset loop.
- Cost: app image 0x34750 bytes (about 210 KB, 80 % of the smallest app partition free);
  build needs ESP-IDF, Alire, a native GNAT and a generated runtime.

## HAL changes made for this board

All additive, contracts of existing subprograms unchanged; `gnatprove` residuals of
`esp32c3_pac`, `esp32c3_hal` and `spike3_esp` equal the clean-HEAD ones.
- `esp32c3_pac`: `SYSTEM_CTRL` (clock/reset registers), `IO_MUX` (GPIO2/6/7),
  `SPI_CLK_GATE` in `SPI2`.
- `esp32c3_hal`: `ESP32C3.Clocks` (`Enable_SPI2`, `Enable_GDMA`); `ESP32C3.SPI2`:
  `Route_Default_Pins`, `Enable_DMA`, and `Start_Transfer` now latches the
  shadowed configuration with `SPI_CMD.UPDATE` (bounded spin, `Other_Error` if it
  never completes); the DMA scratch base became a crate configuration value
  `DMA_Scratch_Base` (default unchanged, 0x3FC80000). Under IDF that range is IRAM
  *code*: `esp32c3_hal.DMA_Scratch_Base = 0x3FCB0000` in this crate's `alire.toml`,
  reserved from the heap in `main/dma_scratch.c` (`CMakeLists.txt` checks the two
  agree).
- `spike3_esp` (shared source): `Platform.Initialize` replaces the direct
  `ESP32C3.UART0.Enable`; the host variant behaves as before.

## Not verified / known gaps

- Run only in Espressif's QEMU (ESP32-C3 machine, built from the `nixpkgs-esp-dev`
  recipe with `riscv32-softmmu`): boot, runtime, tasking, `delay until`, UART0
  records and the verdict line work; the sensor path ends in
  `ADA-MACHINE-TEST: FAIL INIT-TIMED_OUT` as expected without a GPSPI model. The
  real SPI/GDMA data path, the interrupt attachment and the IOMUX routing are untested.
- `Main`'s retry loop never retries (`BME280.Initialize` is chained: it returns at
  once while `Status` is not `Ok`); pre-existing, visible in a normal-mode run.
- `Divisor => 4` is 20 MHz at 80 MHz, above the BME280's 10 MHz SPI limit; left as is.
- The polled `ESP32C3.SPI2.Push` does not latch its configuration with `UPDATE`
  (unused by this spike).
