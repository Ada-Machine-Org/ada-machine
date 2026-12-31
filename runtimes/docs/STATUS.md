# What has been tested

*Built*: the runtime and the test programs compile and link. *Simulator*: they pass in the named simulator. *Board*: they pass on the hardware. Only the last makes a runtime ready for production; [boards/](../boards/) has the images for it. Renode and QEMU have no clock controller for these chips, so the clock set-up is tested only where the table names a model of our own.

| Runtime | Built | Simulator | Board |
|---|---|---|---|
| `light_stm32f4`, `light_tasking_stm32f4`, `embedded_stm32f4` | yes | QEMU `netduinoplus2` (F405, F407) | no |
| `light_nrf52`, `light_tasking_nrf52`, `embedded_nrf52` | yes | Renode (nRF52840) | no |
| `light_samd51`, `light_tasking_samd51`, `embedded_samd51` | yes | Renode, processor and SysTick only | no |
| `light_samd21`, `light_tasking_samd21` | yes | Renode, processor and SysTick only | no |
| `light_rp2040`, `light_tasking_rp2040`, `embedded_rp2040` | yes | rp2040js with our clock and reset model | [Pico](#on-boards) |
| `light_rp2350`, `light_tasking_rp2350`, `embedded_rp2350` | yes | rp2350js with our clock and reset model; overflow of the main stack only as `test_armv8m` in QEMU | no |
| `light_mpfs`, `light_tasking_mpfs`, `embedded_mpfs` | yes | QEMU `microchip-icicle-kit` (harts 1 to 4; `lim`, `envm`, `ddr`) and `sifive_u` (FU540); not the scratchpad settings | no |
| `light_esp32c3`, `light_tasking_esp32c3`, `embedded_esp32c3` | yes | Espressif's QEMU `esp32c3`, esp-develop-9.2.2-20260417 (`ram` and `flash`); it has no PLL | no |
| `light_esp32`, `light_tasking_esp32`, `embedded_esp32` | yes | QEMU `esp32` of Espressif, from the ROM on | [ESP32-CAM](#on-boards) |
| `light_esp32s3`, `light_tasking_esp32s3`, `embedded_esp32s3` | yes | QEMU `esp32s3` of Espressif, from the ROM on | no |
| `light_esp8266`, `light_tasking_esp8266`, `embedded_esp8266` | yes, but `allocation`, `containers` and `library` do not fit | QEMU with [our machine `esp8266`](chips/esp8266.md#how-it-is-tested), from the boot ROM on | [ESP-F DevKit](#on-boards) |
| `light_teensylc`, `light_tasking_teensylc` | yes | Renode with our clock, watchdog and timer models | no |
| `light_teensy32`, `light_tasking_teensy32`, `embedded_teensy32` | yes | Renode with our clock, watchdog and timer models | [Teensy 3.2](#on-boards) |
| `light_teensy3x`, `light_tasking_teensy3x`, `embedded_teensy3x` | yes | Renode with our clock, watchdog and timer models (Teensy 3.5, 3.6) | no |
| `light_teensy4`, `light_tasking_teensy4`, `embedded_teensy4` | yes | Renode with our clock, voltage, memory and watchdog models | no |
| `light_avr` | all 203 chips | `tools/avr_sim.py`, all chips. QEMU: ATmega168, 328P, 1280, 2560. simavr: 33 more or the same | [Uno](#on-boards), ATmega328P only |
| `light_tasking_avr` | all 40 chips | `tools/avr_sim.py`, all chips. QEMU: ATmega1280, 2560. simavr: ATmega128, 1284P | no |

## On boards

All images of [boards/](../boards/) for these boards have passed, on 2026-12-30. One board of each kind was used, with the default settings of its file in `boards/`; other settings, clocks and memory sizes have not run.

| Board | Images | Built from | How the result was read |
|---|---|---|---|
| Raspberry Pi Pico | 31: `light`, `light_tasking`, `embedded` | `adbf57d` | Text of the test, read from the memory after a reset into the boot loader |
| Arduino Uno | 4: `light` | `adbf57d` | LED |
| Teensy 3.2 | 30: `light` 4, `light_tasking` 9, `embedded` 17 | `e024eb7` | `light-console` by the LED. All of them with three instructions changed, so that a pass, and only that, brings the boot loader back |
| ESP-F DevKit v4 (ESP8266), images `esp8266_nodemcu` | 27: `light` 4, `light_tasking` 8, `embedded` 15 | `e024eb7` | `light-console` by the LED. All of them with the code for the LED changed, so that the serial line follows the LED; a computer measured the flashes |
| ESP32-CAM on its USB adapter, images `esp32_devkit` | 33: `light` 5, `light_tasking` 10, `embedded` 18 | `b33631b`, not by CI | As on the ESP8266; the board has no LED at GPIO 2 |

- **Counter-checks**: on the Uno an image with a wrong initial value makes the LED show check 1. On the Teensy a crash instead of the pass does not bring the boot loader back. On the ESP8266 an image with a wrong expected value in check 4 was read as "check 4 failed", and so was one on the ESP32.
- **Pico, not in the images**: `wake_up`, `own_fault_handler` and its variants `_event`, `_instruction`, `_line`, `_raise` and `_task`, 15 runs in the three profiles, built outside of CI from an earlier state of the fault handler, before its last corrections. With the old context switch a wake-up was late until the next alarm, up to 2 s.
- **ESP8266, clock**: in `light_tasking` and `embedded` the flashes came 1.00 s apart, measured with the clock of the computer over a few seconds. So the processor runs at its 160 MHz.
- **ESP8266, `exceptions_deep`** takes 11 minutes, with the LED on all the time; the Teensy needs 20 s. One task interrupts the other after a fixed time, so a slow chip has hardly any time left for the other one.
- **ESP32, found on the board**: up to `e2711b4` every program with tasking stopped at its first delay, because the chip takes the alarm "never" for one that has passed. QEMU does not. The images of `light` were not affected. The 33 images that passed have the correction, with a limit of 2 ** 62 ticks for the alarm. QEMU needs a lower one, so it is 2 ** 50 since then, which has not run on the board. The images were built with a GNAT-LLVM 16.1.8-dev on macOS, not with the compiler of CI.
- **Not run on any board**: the other fault handler tests, and the images `contracts_*`, which are newer than these runs. The images ran only until their result was read, most of them for less than a minute.

The families `test_*` are QEMU boards for our tests of a processor core. They are not runtimes for a product.

## The embedded profile on other processors

The parts that all chips share have passed `console`, `exceptions`, `finalization`, `heap`, `containers` and `unhandled` in QEMU for these instruction sets as well. SAMD21 has no `embedded` runtime: the program and its unwinder fit, but not two stacks of 4 KB, a heap and data into 32 KB.

| Instruction set | QEMU machine | Tables |
|---|---|---|
| Armv6-M (Thumb-1 code on a Cortex-M4) | `mps2-an386` | EHABI |
| Armv7E-M without FPU | `mps2-an386` | EHABI |
| Armv7E-M, FPU with double precision | `mps2-an500` | EHABI |
| Armv8-M | `mps2-an505` | EHABI |
| rv64gc | `microchip-icicle-kit` | DWARF |
| rv32imc | `sifive_u` with 32 bits | DWARF |
| Xtensa, call0 ABI | `sim`; without `containers`, which does not fit the ESP8266 | DWARF |

## Size

`tests/console` for the STM32F407 with the default settings, in bytes. The stacks are for the main program and, in `embedded`, 2 KB for interrupts.

| Runtime | Code and constants (text) | data | bss | Stacks |
|---|---|---|---|---|
| `light_stm32f4` | 7 176 | 12 | 2 208 | 4 096 |
| `light_tasking_stm32f4` | 8 924 | 36 | 2 688 | 4 096 |
| `embedded_stm32f4` | 29 312 | 880 | 8 828 | 10 240 |
