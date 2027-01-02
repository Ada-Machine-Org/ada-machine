<!-- SPDX-License-Identifier: Apache-2.0 -->

# Findings: STM32F4

Package `STM32_PAC` 2027.1.2 with the STM32F407 and the STM32F446; the same demos and proofs also pass with the
package made from the commit 1abeba0 of the SVD repository. What is said about the F401 and the F411 comes only from a
look at their packages. The form is the one of [FINDINGS.md](../FINDINGS.md).

The server of ST was not reachable while the drivers were written. So everything about the manuals RM0090, RM0390
and ES0182 comes from memory, compared with the C sources of ST's HAL where they say the same. **Check the numbers
of chapters and tables before you quote them.** Nothing ran on a real board.

## Wrong

### The controllers of SPI have the name of an I2S extension

- **Chip and package:** STM32F401, F407, F411: `STM32_PAC.I2S2ext`. STM32F446: `STM32_PAC.SPI`.
- **Wanted:** `with package S is new STM32_PAC.SPI.Instance (<>);`
- **Written:** two files with the name `STM32_HAL.SPI_Registers`, one in `src/stm32f407/`, one in `src/stm32f446/`.
  Each only renames the package of its chip. The tool that builds the demos got a source directory for each chip.
- **Evidence:** with `Device = stm32f446`: `file "stm32_pac-i2s2ext.ads" not found`. The package has the instances
  `I2S2ext`, `SPI2`, `SPI3`, `I2S3ext` and `SPI1`. Their names have no common start, so svdgen takes the first one.
- **How bad:** high. Nobody looks for SPI1 in `I2S2ext`, and no source works for both chips.
- **Proposal:** svdgen takes `<groupName>` (here `SPI`) if the common start of the names is shorter than two
  characters. In the SVD, `I2S2ext` and `I2S3ext` should have a group of their own: they are no SPI controllers, but
  now a driver for SPI accepts them without a message.

### The package of a timer or an ADC has another name on another chip

- **Chip and package:** all four STM32F4. Seen in the packages; there is no driver for a timer or the ADC here.
- **Wanted:** `with package T is new STM32_PAC.TIM_Basic.Instance (<>);`, or any name that is the same on all chips.
- **Evidence:** TIM1 has the plain package `TIM1` on the F401 and F411, and is `TIM_5.TIM1` on the F407 and F446. TIM6
  and TIM7 are in `TIM_2`. TIM2 and TIM5 have no `Instance`. TIM9, TIM10, ADC1 and the OTG packages change in the same
  way. The numbers in `TIM_2` to `TIM_5` are only the order in which svdgen found different timers.
- **How bad:** high for a library, and nobody finds TIM6 in `TIM_2`.
- **Proposal:** names from a patch for each kind of timer, such as `TIM_BASIC`, `TIM_GP16`, `TIM_GP32` and
  `TIM_ADVANCED`, and a test in CI that a peripheral is in the same package on all chips of a family.

### Ports A, B and the others are three unrelated packages

- **Chip and package:** both, `STM32_PAC.GPIOA`, `STM32_PAC.GPIOB`, `STM32_PAC.GPIO`.
- **Wanted:** one driver for all ports: `with package P is new STM32_PAC.GPIO.Instance (<>);`
- **Written:** `STM32_HAL.Port_A`, `.Port_B` and `.Port_C_To_H`: three units of about 160 lines that differ only in
  the names of types and in the package. Each has 14 unchecked conversions to words, and a signature package on top.
- **Evidence:** `new E2 (STM32_PAC.GPIOA)` gives `actual parameter must be instance of "Instance"`. The registers
  are the same in all ports. Only the values after a reset are different, in MODER, OSPEEDR and PUPDR, because the
  pins of the debugger are in ports A and B.
- **How bad:** high. Each driver that gets a pin needs this, and the three copies can become different.
- **Proposal:** keep `GPIOA` and `GPIOB` as they are: with `GPIOA.MODER := (MODER2 => Alternate, others => <>)`, their
  defaults keep the pins of the debugger. And add both ports as instances of `STM32_PAC.GPIO` too, each with constants
  for its own values after a reset, such as `MODER_Reset`. Then a driver for all ports is possible, and no program
  breaks. Only to put all ports into one package would be wrong, because its defaults would switch the debugger off.

### `others => <>` clears flags that the program has not seen

- **Chip and package:** both, `USART.SR` and `I2C.SR1`.
- **Wanted:** clear one flag: `U.SR := (TC => False, others => <>);` or `U.SR.TC := False;`
- **Written:** `U.SR := (TC => False, RXNE => True, LBD => True, CTS => True, others => <>);`
- **Evidence:** these flags are cleared by writing 0, and writing 1 does nothing. The defaults are the values after
  a reset, so `RXNE : Boolean := False` writes 0. The first line loses a received byte, and the second one is a read
  and a write, so it loses a flag that comes between them. Neither the compiler nor GNATprove has a message. The
  comment "Write 0 to clear" is at each field.
- **How bad:** high, because it looks right, works in every simple test, and fails seldom.
- **Proposal:** the SVD knows `zeroToClear`. For a register with such fields, svdgen writes a comment at the object: a
  component must not be assigned alone, and the defaults clear these flags. Later also a constant `SR_Keep` with the
  values that do nothing, for `(SR_Keep with delta TC => False)`. Do not change the defaults themselves: they are the
  values after a reset everywhere, and a program may rely on this.

## Awkward

### The streams of a DMA are not an array

- **Chip and package:** both, `STM32_PAC.DMA`.
- **Wanted:** `D.ST (Number).CR := (...)`, or `with package S is new STM32_PAC.DMA.Stream_Instance (<>);`
- **Written:** eight times a `case` over all streams, about 170 of the 470 lines of `STM32_HAL.DMA_Stream`.
- **Evidence:** the package has `ST0_CR` to `ST7_CR` and so on, six registers for each stream. In the SVD it is a
  cluster `ST%s` with 8 elements and the step 16#18#. The flags are another `case`: streams 0 to 3 in `LISR`, 4 to 7
  in `HISR`, with the number of the stream in each name.
- **How bad:** medium. It is long, and a typo in one branch is hard to see: the demo copies with all 8 streams
  because of this.
- **Proposal:** for a cluster with `<dim>`, a generic package for one element, as `Instance` is for a peripheral, with
  the interrupt of the stream. That fits to drivers that are generic packages already, and the streams stay different
  objects for SPARK. An array of records is the second choice: for `samd_pac` it cost 55 instructions with GCC where
  the generic package cost 5 to 6. The flags can stay as they are.

### A pin is a name and not a number

- **Chip and package:** both, all ports.
- **Wanted:** `P.MODER (Pin) := Alternate;`
- **Written:** the register as a word, and a mask with a shift: `STM32_HAL.Pin`. The names `Alternate`, `OpenDrain`
  and `AF7` are not used, because they do not fit to a word.
- **Evidence:** `MODER0` to `MODER15` are 16 components. Their types are subtypes of one type, and they have the
  same size, so an array is possible.
- **How bad:** medium. Each driver for pins must do this, and here the checks of the package are lost.
- **Proposal:** the names stay, and fields with `<dim>` that lie side by side with the same type get a second view of
  the register with an array. Not for a register that changes when it is read: `P.MODER (Pin) := Alternate;` reads the
  register twice. This can come later.

### Nothing connects a peripheral with its clock, its DMA stream or its pins

- **Chip and package:** both, `RCC` and all others.
- **Wanted:** `Enable (U.Clock);`
- **Written:** `STM32_HAL.Clocks` compares `U.Interrupt` with the constants of `STM32_PAC.Interrupts` to find the
  bit in RCC. A port has no interrupt: there the program has to give the letter of the port a second time. Channel
  and stream of a DMA are free numbers.
- **Evidence:** `new STM32_HAL.Port_C_To_H (STM32_PAC.GPIO.GPIOC, Clocks.D)` compiles, and the pins do nothing. With
  a wrong channel, `DMA_Serial.Write` waits for ever.
- **How bad:** medium.
- **Proposal:** the SVD has no element for it, so this is work for `vendorExtensions` or a small table in the
  patches. A first step that costs little: a constant `Base_Address` or an enumeration `Name` in each `Instance`, so
  that a driver can ask which peripheral it has, also when there is no interrupt.

### The address of a register is not a number in SPARK

- **Chip and package:** both. For a DMA one needs the address of a data register.
- **Wanted:** `Register => U.DR_Address`
- **Written:** the procedure `Locate_Register` with `U.DR'Address`, which is not in SPARK.
- **Evidence:** GNATprove: `attribute "Address" outside an attribute definition clause is not allowed in SPARK
  [E0002]`.
- **How bad:** medium. It is small, but each driver with a DMA needs it, and the rest of the driver could be proved.
- **Proposal:** constants in `Instance`, for example `DR_Address : constant Integer_Address := Base + 16#4#;`, at
  least for registers that a DMA can use. The same number can then be in the aspect `Address`.

### UART4 and UART5 have a package of their own

- **Chip and package:** both, `STM32_PAC.UART` beside `STM32_PAC.USART`.
- **Wanted:** `new STM32_HAL.Serial (STM32_PAC.UART.UART4)`
- **Written:** nothing. The driver does not have these two.
- **Evidence:** `actual parameter must be instance of "Instance"`. The two do not have GTPR and the bits for a clock
  and CTS, so the types differ. All that the driver uses is the same.
- **How bad:** medium.
- **Proposal:** put them in the package of the USART, and say in a comment which registers they do not have. Then a
  driver is possible, and the price is that the package offers registers that two instances do not have. First comes
  the rule about `<groupName>` from the finding about SPI: without it, the package would get another name.

### Different names and types for the same thing

- **Chip and package:** both.
- **Evidence:** TXE has the values `TxNotEmpty` and `TxEmpty` in USART, but `NotEmpty` and `Empty` in SPI and I2C.
  RXNE is Boolean in USART, but an enumeration in SPI and I2C. The bits that allow an interrupt are `Enabled` in
  USART, but `NotMasked` in SPI. In I2C, the field `START` has the value `Start`, and `STOP` the value `Stop`, and
  `ACK` the value `ACK`. In the comments of I2C: "Adress mismatched", "acket error checking register".
- **How bad:** low. One has to look at the package each time.
- **Proposal:** patches in the SVD: Boolean for flags and `Enabled`/`Disabled` for bits that allow something, in all
  three packages. The two typos too. This changes names, so it is for before the release, or never.

### Each bit of RCC has a type of its own

- **Chip and package:** both, `RCC`.
- **Wanted:** one procedure that gets the bit to switch on, or `APB1RSTR.USART2RST := False;`
- **Evidence:** the package for the F407 has 91 types for bits that enable a clock, all with `Disabled` and `Enabled`.
  And 113 fields, such as the bits for a reset, have only one name, for the value 1, so they are numbers and not
  Boolean.
- **How bad:** low: `STM32_HAL.Clocks` needs a `case` anyway.
- **Proposal:** subtypes of one type for the bits with the same names; this can come later. Boolean for the bits where
  only the value 1 has a name; this changes a type, so decide it before the release.

### SPI4 only exists on one of the chips

- **Chip and package:** STM32F446: `SPI.SPI4`, `RCC.APB2ENR.SPI4EN`.
- **Written:** nothing. `STM32_HAL.Clocks` can't name the bit, because the same source is for the F407.
- **How bad:** low. Each library for more than one chip has this, and Ada has no conditional compilation.
- **Proposal:** none for the packages. A source directory for each chip is the way.

### A register is not a synchronized object

- **Chip and package:** both, every register that an interrupt handler uses.
- **Wanted:** a protected object that owns the registers of its peripheral, without a message of GNATprove.
- **Written:** the same, and a list of messages that we accept (`known` in `family.toml`).
- **Evidence:** `high: possible data race when accessing variable "stm32_pac.usart.usart2.cr1"`, although only
  operations of the protected object use CR1. SPARK wants `Part_Of` for the variable, which another package can't
  have. The same for `HIFCR` of the DMA, which the program and the handler write. That is right here, because
  writing 0 does nothing. Also `medium: this interrupt might be reserved` for each handler: this comes from the
  runtime, not from the packages.
- **How bad:** medium. Each driver with a handler has such a message, and a real race looks the same.
- **Proposal:** keep it as it is, and say in the README of svdgen which messages are to be expected. With `Atomic`,
  the message is gone in a small test with two tasks. But then GNATprove also says nothing about a field that one task
  changes with a read and a write while the other one writes the register, and this is a real race. And GNAT-LLVM adds
  a `dmb` at each access. `hal.py` has a small check of its own for the worst case, `only_protected`.

### GNATprove warns about code that is right

- **Evidence:** `statement has no effect` and `unused assignment` where an instance does not use a branch, and where
  a register is only read to clear a flag. The proof `light` has 152 of these beside 1647 checks.
- **How bad:** low: they are warnings, no failed checks.
- **Proposal:** none for the packages.

## Good

- **Whole registers.** `I.CR1 := (PE => Enabled, STOP => Stop, others => <>);` is short, in SPARK, and one write.
  Except for the flags above, the values after a reset are the right defaults for the other fields.
- **The same machine code as by hand.** Writing CR1 is one store, and changing one field is one load, one `orr` and
  one store, with both compilers and also through a generic driver. Two fields changed in a local copy are one load
  and one store.

  | `-O2` | package | by hand |
  |---|---|---|
  | `CR1 := (UE, TE, RE, others => <>)`, GNAT-LLVM | `movw movt movw strh` | `movw movt movw str` |
  | the same, GCC | `ldr movw strh` | `mov movw str` |
  | `CR1.TXEIE := Enabled`, GNAT-LLVM | `movw movt ldrh orr strh` | `movw movt ldr orr str` |
  | the same, GCC | `ldr ldrh orr strh` | `mov ldr orr str` |

  USART, I2C and SPI are accessed with 16 bits, because the SVD says so, and DMA, GPIO and RCC with 32 bits. The
  manual allows both for the first three.
- **`Instance` as a formal package.** One driver is for USART1, 2, 3 and 6, another one for all I2C. What depends on
  the instance is a constant, so no branch of `STM32_HAL.Clocks` and no `case` of the DMA driver is left in the
  code: clearing the flags of a stream is one store.
- **The interrupt is in the instance.** `Attach_Handler => Interrupt_ID (U.Interrupt)` can't take the interrupt of
  another peripheral. `STM32_PAC.Interrupts` has the names of the data sheet.
- **Enumerations in the sequences.** `Duty2_1`, `NAK`, `Next` for POS and `SlaveNotSelected` say what the manual
  says. In the driver for I2C, where the order of the bits matters, this helps a lot.
- **Comments.** "Reading changes it" and "Write 0 to clear" are at the right places.
- **Two chips.** All drivers except SPI have the same source for the STM32F407 and the STM32F446.
- **Two compilers.** No source differs between GNAT-LLVM and GCC.
- **SPARK.** The drivers are proved with level 1, for the instances in `proof/`: more than 1800 checks without
  interrupts for the STM32F407, about 900 for the STM32F446 and 290 with interrupts, except for the messages above.
  Not in SPARK are `STM32_HAL.Memory`, `STM32_HAL.DMA_Copy` and `Locate_Register`: each takes an address, and two have
  machine code for a memory barrier.

## What the simulator showed

Renode has models for all of this, but they forgive much: there is no time for a byte, an overrun is not possible, a
DMA is finished at once, and clocks and pins do not matter. So `models/strict.cs` has our own models. They need time
for each bit and log an error for a wrong order, a missing clock, a wrong pin or a lost byte. We tried three
mistakes, and the models found each: no clock for the USART, no wait for BSY at the end of an SPI transfer, and an
acknowledge for the last byte over I2C.

The demo `sensor_i2c` with the I2C of Renode first passed with GNAT-LLVM and failed with GCC, where the sensor gave
other registers. The reason is the model: a byte needs 190 ns there, so the second byte came before the program had
set STOP after the first one. On a chip, there are 22 us for it at 400 kHz. The demo now runs with a faster
processor. It is still a hint for a real board: a handler of more than 20 us at this moment does the same. A strict
model is only as good as what its author knows about the chip: it is no proof that a driver works on a board.

## What was checked

- The demos in `family.toml` ran in Renode 1.17.1, with GNAT-LLVM and with GCC: with the models of Renode, with ours,
  or with both. The demos for the STM32F446 ran on the STM32F407 of Renode.
- The errata sheet ES0182 says that the I2C can report a bus error that did not happen, and that the transfer is
  right. This is from memory. `STM32_HAL.I2C_Controller` clears the flag and goes on, and `i2c_memory` tests it with
  our model.
- Not tested: a real board, the STM32F401 and F411, other speeds than those in the demos, USART3 and USART6, and I2C
  at more than 400 kHz.
