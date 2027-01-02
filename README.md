<!-- SPDX-License-Identifier: Apache-2.0 -->

# HAL test drivers

This branch has small drivers for UART, I2C, SPI and DMA, written in Ada and SPARK. They use the register
packages of [ada-machine-svd](https://github.com/Ada-Machine-Org/ada-machine-svd) and the
[runtimes](https://github.com/Ada-Machine-Org/ada-machine-runtimes) of Ada Machine.

**These drivers are tests, not a product.** They answer one question before the next release of the register packages:
is it easy to write drivers with them? So the second result is [FINDINGS.md](FINDINGS.md), the list of what was good,
awkward or wrong in the packages, ranked by what to change before the release. Do not use the drivers in your project:
nothing here ran on a real board, only in simulators.

| Directory | Content |
|---|---|
| `common/` | no registers of a microcontroller: types, the signature of a bus, a driver for the sensor BME280 |
| `avr/`, `stm32f4/`, `rp2040/`, `samd51/` | drivers and demos for one family |
| `tools/` | builds the demos, runs them in a simulator, and runs GNATprove: see [tools/README.md](tools/README.md) |

## How it is built up

A driver is a generic package. Its parameter is an instance of a register package, so one driver is for all
peripherals of this kind:

```ada
package Console is new AVR_HAL.Serial (AVR_PAC.USART.USART0);
```

The packages in `common/` connect a driver to a device. Each `new` is one layer that the compiler
removes again. Only `HAL.SPI_Registers` needs something while the program runs: a buffer on the stack, twice as long
as the data:

```ada
package Bus       is new HAL.I2C_Bus (Controller.Write, Controller.Read, Controller.Write_Read);
package Registers is new HAL.I2C_Registers (Bus, Address => 16#76#);
package Sensor    is new BME280 (Registers.Registers);
```

With `HAL.SPI_Bus` and `HAL.SPI_Registers` the same driver works over SPI.

| Package | What it is |
|---|---|
| `HAL` | types for bytes, frequencies, the address on an I2C bus, and the result of a transfer |
| `HAL.I2C_Bus`, `HAL.SPI_Bus` | the signature of a controller: what a driver of a family has to offer |
| `HAL.Register_Bus` | the signature of a device with registers of 8 bits |
| `HAL.I2C_Registers`, `HAL.SPI_Registers` | make a `HAL.Register_Bus` from a controller |
| `HAL.Byte_Queue` | a queue of bytes, for the protected object of a driver with an interrupt |
| `HAL.Text` | text over a driver that writes bytes |
| `BME280` | the driver of the sensor |
| `BME280_Check` | the demo with the sensor, the same for all families |
| `BME280_Registers` | the registers of the sensor, made by svdgen |

## Registers of the sensor

`common/bme280.svd` describes the registers of the BME280. The files in `common/generated` come from it. To
make them again after a change, put `svdgen` of ada-machine-svd in `PATH`:

```bash
tools/hal.py registers
```

They were made with svdgen 2027.01.002, and the one of 1abeba0 makes the same files.

## Build, run and prove

```bash
tools/hal.py list                   # all demos and proofs
tools/hal.py build stm32f4          # builds the demos of a family
tools/hal.py run rp2040 i2c         # builds one demo, runs it in a simulator, and compares the output
tools/hal.py run rp2040 --compiler=gcc
tools/hal.py prove samd51           # GNATprove, always with a level
tools/hal.py test                   # the packages in common/, on your computer
```

This downloads the register packages and the runtimes, and needs the compiler, `gprbuild` and a simulator in
`PATH`. [tools/README.md](tools/README.md) says which.

**The AVR drivers need register packages that are not released yet.** In 2027.01.002, `UBRR` is a number on most
chips, and there the demos for the ATmega328P and the ATmega2560 do not compile. Make the packages with the `svdgen`
of ada-machine-svd, from the commit 1abeba0 or a later one, and name their directory:

```bash
tools/hal.py run avr --pacs=DIRECTORY   # with DIRECTORY/avr_pac-VERSION/src/CHIP/*.ads
```

The other families work with 2027.01.002 and with these packages.

## The drivers, and what was tested

Every demo ran compiled with GNAT-LLVM and with GNAT GCC, except those for the RP2350: there was no simulator for it.
"Ours" is a model of the peripheral in this repository, written from the same source as the driver: the data sheet,
for the RP2040 the text in the packages and the pico-sdk, and for the STM32F4 memory and ST's C sources, because the
manuals could not be opened. Such a model finds a wrong order or a missing clock, but not a data sheet that we
understood wrongly.

| Driver | Chips | Ran in | Only compiled or proved |
|---|---|---|---|
| `AVR_HAL.Serial` | ATmega328P, 2560 | simavr | |
| `AVR_HAL.Buffered_Serial` (interrupts) | ATmega2560 | simavr | USART3: proved |
| `AVR_HAL.I2C` | ATmega328P, 2560 | simavr | |
| `AVR_HAL.SPI`, `.Pin`, `.Stopwatch` | ATmega328P | simavr | ATmega2560: proved |
| `AVR_HAL.Mega0_Serial` | ATmega4809 | ours, in Python | |
| `STM32_HAL.Serial`, `.Interrupt_Serial` | STM32F407; `Serial` also F446 | Renode, and ours | |
| `STM32_HAL.DMA_Stream`, `.DMA_Serial`, `.DMA_Copy` | STM32F407 | Renode, and ours | |
| `STM32_HAL.DMA_Events` (interrupts) | STM32F407 | ours | |
| `STM32_HAL.I2C_Controller` | STM32F407 | Renode, and ours | |
| `STM32_HAL.SPI_Controller` | STM32F407, F446 | ours | |
| `RP_HAL.Serial`, `.Serial_Interrupt` | RP2040 | rp2040js with our UART | RP2350: compiled and proved |
| `RP_HAL.I2C`, `.SPI` | RP2040 | rp2040js with our devices | RP2350: compiled and proved |
| `RP_HAL.DMA_Channel`, `.Serial_DMA`, `.SPI_DMA` | RP2040 | rp2040js | RP2350: compiled and proved |
| `SAMD_HAL.Serial`, `.Serial_Interrupt` | SAMD51, SAMD21 | Renode with ours | |
| `SAMD_HAL.I2C`, `.SPI` | SAMD51, SAMD21 | Renode with ours | |
| `SAMD_HAL.DMA`, `.Serial_DMA` | SAMD51, SAMD21 | Renode with ours | |
| `BME280` over I2C and SPI | all four families | as above, with a model of the sensor | |

The STM32F446 runs in Renode on the STM32F407 that Renode has: for these drivers both are the same.

What the proofs say, and what not:

- GNATprove finds no possible error at run time in the drivers, and shows that the demos respect the preconditions. It
  does not show that a driver does the right thing with the chip.
- Small parts are not in SPARK: those that need the address of a register or of an array for a DMA. Each has a
  comment.
- **For the drivers with an interrupt, the proof says nothing about data races on registers.** GNATprove reports each
  such register, and `family.toml` accepts these messages. [FINDINGS.md](FINDINGS.md) says why.

## Licence

Apache-2.0. The drivers are written from the data sheets and reference manuals; each file names its source.
