<!-- SPDX-License-Identifier: Apache-2.0 -->

# Findings

What was good, awkward or wrong when these drivers were written with the register packages 2027.01.002. Each finding
was looked at by a second reader, and the proposals here are the corrected ones.

- **Wrong**: the description does not fit the data sheet, or a correct driver is not possible with it.
- **Awkward**: it works, but the code is longer or less clear than it should be.
- **Good**: what should stay as it is.

The details are in the files of the families. Each finding there has: chip and package, what we wanted to write, what
we had to write, the evidence, how bad it is, and a proposal.

| Part | Findings |
|---|---|
| a device behind a bus (`svdgen remote`) | [below](#a-device-behind-a-bus) |
| all families | [below](#for-all-families) |
| AVR | [avr/FINDINGS.md](avr/FINDINGS.md) |
| STM32F4 | [stm32f4/FINDINGS.md](stm32f4/FINDINGS.md) |
| RP2040 and RP2350 | [rp2040/FINDINGS.md](rp2040/FINDINGS.md) |
| SAMD51 and SAMD21 | [samd51/FINDINGS.md](samd51/FINDINGS.md) |

## In short

The packages are good to write drivers with. A driver is a generic package with an `Instance` as its parameter, the
same source is right for several chips and for both compilers, and the code is what one would write by hand. We found
no wrong address and no wrong field in the registers that the drivers use.

Three things should change before the release 2027.01.003, because a name or a type can't change later without
breaking programs: the names of packages that depend on the order of peripherals, fields that have another type on
another chip, and names that say the wrong thing.

## All findings, ranked

"When" says what to do:

- **Before**: a name or a type changes. Do it before 2027.01.003, or decide to keep it.
- **In 003**: it breaks no program and costs little.
- **Later**: it breaks no program, so it can wait.
- **Keep**: it is good.

Rank 1 is the most important in its group.

| When | Rank | Package | Kind | Finding | Proposal |
|---|---|---|---|---|---|
| Before | 1 | STM32 `I2S2ext` | wrong | SPI1 to SPI3 are in the package `I2S2ext` on the F401, F407 and F411, and in `SPI` on the F446. No source works for both | take `<groupName>` if the common start of the names is shorter than 2 characters, and give `I2S2ext` and `I2S3ext` a group of their own |
| Before | 1 | STM32 `TIM_2` to `TIM_5`, `TIM1`, `ADC1`, `OTG_*` | wrong | the package of a timer, the ADC or the USB has another name on another chip, and the numbers mean nothing: `TIM_2` has TIM6 and TIM7 | fixed names from a patch (`TIM_BASIC`, `TIM_GP16`, `TIM_GP32`, `TIM_ADVANCED`), and a test in CI: a peripheral is in the same package on all chips of a family |
| Before | 2 | AVR `SPI`, `USART`, `TC16`, `TC8` | wrong | the same field has different types: `SPR` is `Bits_2` on 108 chips, and one of three enumerations on 13 | `SPR : Bits_2` everywhere, the same for `CPOL`, `CPHA`, `UCPOL`, `UPM`, `USBS`; a test in CI with a list of the real differences, such as `UMSEL` |
| Before | 2 | RP `IO_BANK0` | awkward | `FUNCSEL` has a type of its own for each pin, so a driver for pins needs a `case` with 30 branches | one type for all pins, with names for `SPI` = 1, `UART` = 2, `I2C` = 3, `PWM` = 4, `SIO` = 5, `PIO0` = 6, `PIO1` = 7, on the RP2350 `PIO2` = 8, and 31 for no function |
| Before | 2 | RP `I2C` | wrong | the names in `IC_INTR_MASK` say the opposite: `ENABLED` = 0 is an interrupt that is off. 87 enumerations, nearly all for one bit | Boolean for `IC_INTR_MASK`; for the other flags of one bit also now, or not at all |
| Before | 2 | SAMD `SERCOM` | wrong | `TXPO_PAD3` is TxD on pad 0, and `DOPO_PAD2` is data on pad 3: the number is the value and not the pad | `TXD0_XCK1`, `TXD0_RTS2_CTS3`, `TXD0_XCK1_TE2` and `DO0_SCK1`, `DO3_SCK1` |
| Before | 2 | SAMD21 and SAMD51 `SERCOM` | awkward | `DATA`, `BUSSTATE` and `DOPO` have other types on the other chip | the four names of `BUSSTATE` also for the SAMD21; `DATA` the same on both |
| Before | 2 | STM32 `UART` | awkward | UART4 and UART5 have a package of their own, so a driver for a USART does not take them | put them into the package of the USART, if wanted; only after the rule about `<groupName>` |
| Before | 3 | AVR `TWI`, `USART` | awkward | the status of the TWI is `TWS7_3` without names, and so is `UCSZ` | name it `TWS` and name the values; now or never |
| Before | 3 | RP `DMA` | awkward | `CHn_AL1_CTRL` to `AL3_CTRL` are `Bits_32`, but are the same register as `CTRL_TRIG` | the type of `CTRL_TRIG` |
| Before | 3 | STM32 `USART`, `SPI`, `I2C`, `RCC` | awkward | the same flag has other names in each package; 113 fields of RCC (F407) have a name only for the value 1, so they are numbers | Boolean for flags and for these fields; now or never |
| Before | 3 | SAMD `PORT`, `SERCOM` | awkward | `EVACT1` to `EVACT3` have no names, but `EVACT0` has; doubled names such as `CHSIZE_CHSIZE_8_BIT` | a patch with `derivedFrom`; svdgen leaves out the prefix that the value has already; now or never |
| In 003 | 1 | all | wrong | GNATprove can't prove the address of a register in a package for a chip: 22 messages for one UART that a driver instantiates | `Alignment => Size / 8` at each register object, 1 where the address is odd (276 registers of 16 bits on AVRs). For record types: 1 in the mode `remote`, otherwise their size up to the width of the bus |
| In 003 | 2 | all | awkward | there is no address of a register in SPARK for a DMA, and a normal instance does not show its `Base` | constants in each `Instance`: `Base_Address`, and `NAME_Address` for each register |
| In 003 | 2 | AVR | wrong | nothing says that a read of `UDR`, `SPDR`, `USIDR`, `RXDATAL`, `RXDATAH` and `DATA` changes something | patches with `readAction`. The drivers still prove with it |
| In 003 | 2 | AVR | wrong | nothing says that writing 1 clears `TXC`, `TWINT`, `TIFR`, `INTFLAGS` and `STATUS`, and toggles `PIN` | patches with `modifiedWriteValues`, and a comment at the field |
| In 003 | 2 | AVR | wrong | 161 of 208 SVDs have no values after a reset, so `others => <>` gives 0: 5 bits for each byte of the USART | a comment in each of these packages; later patches for the values that are not 0 |
| In 003 | 2 | AVR `USART.UBRR` | awkward | an aggregate that is assigned directly to a register wider than the bus writes the bytes in the wrong order, or twice | a comment at each such register: "assign a constant or a variable, not an aggregate or a component"; name it in the notes of the release |
| In 003 | 2 | STM32 `USART.SR`, `I2C.SR1` | wrong | `(TC => False, others => <>)` also clears flags that the program has not seen, and so does `SR.TC := False` | a comment at each register with `zeroToClear`; later a constant `SR_Keep`. The defaults stay: they are the values after a reset |
| In 003 | 2 | all | awkward | GNATprove reports a data race for each register that a protected object with a handler uses | the README of svdgen says which messages to expect, and that one handler for all interrupts of a peripheral avoids some. No `Atomic`: GNAT-LLVM then adds `cli` or `dmb`, and real races are hidden |
| In 003 | 3 | RP2040 `DMA` | awkward | the default of `CHAIN_TO` starts channel 0 | the sentence that the RP2350 has for it, by a patch. The default stays |
| In 003 | 3 | SAMD51 `SERCOM` | awkward | the interrupts `N0`, `N1`, `N2` do not say what they are for | descriptions by a patch; the names stay |
| Later | 1 | AVR, RP, SAMD | awkward | a single peripheral has no `Instance`, so one driver is not possible for the ATmega328P and the 328PB, or for RESETS through its set and clear addresses | always an `Instance`, with one instance and renamings in the plain package. Breaks nothing, the images are the same; could also be in 003 |
| Later | 1 | STM32 `DMA`, RP `DMA`, `PWM`, `PIO`, SAMD `DMAC` | awkward | the channels of a cluster are single objects: `case` statements with 8 to 32 branches, 400 to 500 lines for one driver | a generic package for one element of a cluster with `<dim>` (5 to 6 instructions). An array of records only as a second view (GCC: 55) |
| Later | 1 | STM32 `GPIO` | wrong | ports A, B and the others are three packages that are not related | add A and B as instances of `GPIO`, with constants such as `MODER_Reset`. `GPIOA` and `GPIOB` stay: their defaults keep the pins of the debugger |
| Later | 2 | SAMD21 `GCLK`, `EVSYS` | wrong | `CLKCTRL`, `GENCTRL` and `GENDIV` can't be read for a chosen ID, because the register of 8 bits is missing | add `CLKCTRL_ID` and so on by a patch |
| Later | 2 | all | awkward | an `Instance` does not know which clock, reset, DMA request or pins belong to it | a constant with the name or the number of the peripheral, later also the clock and the DMA requests |
| Later | 2 | STM32, SAMD, RP | awkward | 16 or 32 components in place of an array: `MODER0` to `MODER15`, `SWTRIG0` to `SWTRIG31` | an array as a second view, and never for a register that changes when it is read, because the change of one element reads it twice |
| Later | 2 | AVR `TC16` | awkward | only one timer of 16 bits has an `Instance` on 36 chips with several | more than one base for an `Instance` |
| Later | 2 | SAMD `DMAC` | awkward | no type for the descriptor in memory, and no names for `TRIGSRC` and for the index of `PCHCTRL` | a record by a patch; the names from the ATDF files |
| Later | 3 | STM32 `RCC` | awkward | 91 types for the bits that enable a clock (F407) | subtypes of one type |
| Later | 3 | SAMD | awkward | a field is an enumeration on one chip and a number with constants on the other, if not all values have a name | write the constants for an enumeration too, so that one text is right for both |
| Later | 3 | RP | awkward | no names for the addresses that set, clear and toggle bits | none of its own: `Base_Address` and an `Instance` for each peripheral are enough, and a sentence about `others` there |
| Later | 3 | `remote` | awkward | one byte order for the whole device, no type for a block of registers | the byte order for each peripheral |
| Later | 3 | SAMD, GCC | awkward | GCC makes 26 instructions for an aggregate that is assigned to an array element, and 4 with a constant | report it to GCC, and a note in the README |
| Keep | 1 | all | good | `Instance` as a formal package: one driver for all equal peripherals, on several chips and with both compilers | none |
| Keep | 1 | all | good | the numbers of the interrupts are in the `Instance`, so a handler can't belong to another peripheral | none |
| Keep | 1 | all | good | the machine code is as by hand. Exceptions: array elements with GCC, and registers wider than the bus | none |
| Keep | 1 | all | good | records with `others => <>` and the names of the data sheet; the comments with the text of the manual | none |
| Keep | 2 | RP, SAMD, STM32 | good | `Effective_Reads` where a read changes something | none |
| Keep | 2 | SAMD `SERCOM` | good | the five views of a SERCOM without a union | none |
| Keep | 2 | AVR `USART.UBRR` | good | `UBRR` is a record on all chips (1abeba0, not in 2027.01.002): a divider over 4095 is an error and not a wrong baud rate | none |
| Keep | 2 | `remote` | good | the byte order is right without code in the driver, and addresses are static constants | none |

"1abeba0" is the commit of the SVD repository with `UBRR` as a record. The AVR drivers need packages made from it.

## A device behind a bus

Package `BME280_Registers.MAP`, which `svdgen remote` made from `common/bme280.svd`.

### Awkward: types without an alignment

- **Wanted:** convert the bytes from the bus to a register:
  `function To_State is new Ada.Unchecked_Conversion (Storage_Element, STATUS_Register);`
- **Written:** one more type for each register, `type State is new STATUS_Register with Alignment => 1;`, and the
  conversion to this type. The same for the arrays of 2 and 3 bytes.
- **Evidence:** GNATprove 16.1, for each of the seven conversions: `high: alignment of source type of unchecked
  conversion might not be an integral multiple of alignment of target type [possible explanation: type
  "CTRL_HUM_Register" doesn't have an Alignment representation clause or aspect]`. For `HUM_Register`: `alignment of
  type "Bytes_2" (which is 1) must be a multiple of the alignment of type "HUM_Register" (which is 2)`.
- **How bad:** medium. Every driver for such a device needs this conversion, so every one of them fails to prove
  without the extra types.
- **Proposal:** svdgen writes `Alignment => 1` for each record in the mode `remote`. That is also true: these bytes
  come from a buffer and have no alignment. In the other packages, a record type gets its size in bytes, up to the
  width of the bus.

### Awkward: one byte order for the whole device

- **Wanted:** `DIG_T1` as a register of 16 bits, as the data sheet has it.
- **Written:** `DIG_T1_LSB` and `DIG_T1_MSB`, and `Low + 256 * High` in the driver. There are 13 such pairs.
- **Evidence:** the BME280 sends the calibration with the low byte first and the measured values with the high byte
  first (data sheet BST-BME280-DS002, chapters 4.2.2 and 5.4.7 to 5.4.9). An SVD has one `<endian>` for the device,
  and the README of svdgen says to describe the other registers byte by byte.
- **How bad:** low for this device, because its calibration is read only once.
- **Proposal:** svdgen could take the byte order of a single peripheral from `vendorExtensions`, or from an option.
  Then the calibration would be a second peripheral with the other order. Each record has its own
  `Scalar_Storage_Order` already, so the packages need nothing new.

### Awkward: a block of registers has no type

- **Wanted:** read pressure, temperature and humidity in one transfer into one record. The data sheet asks for one
  transfer, so that the values belong together (chapter 4.1).
- **Written:** an array of 8 bytes, and three conversions of parts of it.
- **Evidence:** the package has only types for single registers, and addresses.
- **How bad:** low.
- **Proposal:** none for now. If the SVD has a cluster, a record for the whole cluster would do it.

### Awkward: nothing connects an address with its type

- **Wanted:** a generic procedure to read a register, which gets its address and its type from one name.
- **Written:** address and type are two names, `STATUS_Address` and `STATUS_Register`. The compiler accepts the
  address of another register. For a register without fields, as `ID`, only a comment says that the type is `Bits_8`.
- **How bad:** low. The names make mistakes visible.
- **Proposal:** none for now. A type for the addresses would at least forbid to take a value for an address.

### Good

- The byte order is right without any code in the driver: `PRESS_Register` with its 20 bits over three bytes is one
  conversion, on all four families and both compilers.
- Constants for the addresses are static. They can be the bounds of an array, so the driver writes
  `Low (DIG_T1_LSB_Address)` and no numbers.
- `MODE_Field` is an enumeration, because all four values have names.
- The records have default values, so `(OSRS_H => 1, others => <>)` is enough.
- The packages are `Pure`, and add no code to the program except the conversions that it uses.

## For all families

### Awkward: a byte is `Interfaces.Unsigned_8`

- **Wanted:** `U.UDR := Element;` for a `Storage_Element`, the type for bytes in memory.
- **Written:** `U.UDR := AVR_PAC.Bits_8 (Element);`, and the same in the other direction.
- **Evidence:** `expected type "Interfaces.Unsigned_8", found type "System.Storage_Elements.Storage_Element"`
- **How bad:** low: a conversion, without code.
- **Proposal:** none. `Interfaces.Unsigned_8` has shifts, and a register of 8 bits is mostly no byte of memory.

### Awkward: a loop that waits for a bit

- **Wanted:** `while U.UARTFR.TXFF loop null; end loop;`
- **Written in SPARK:** a copy of the register in a block inside the loop, then `exit when not Flags.TXFF;`. And
  GNATprove says `warning: statement has no effect` for the loop, if it does nothing else.
- **Evidence:** `rp2040/demos/hello.adb`. This is a rule of SPARK for volatile objects, not of the packages.
- **How bad:** low.
- **Proposal:** show the form with the copy in the README of svdgen.

### Awkward: a register and the data races of SPARK

- **Wanted:** a driver with an interrupt, proved without exceptions.
- **Written:** a list of messages that the proof accepts, in the `family.toml` of each family.
- **Evidence:** a register is no synchronized object for SPARK, and can't be `Part_Of` a protected object of another
  package. The messages only come if the main program is part of the proof.
- **How bad:** medium. **The list also hides real races. So for these drivers, "proved" says nothing about races on
  registers.** `hal.py` has a check of its own for the worst case, a register that the driver uses outside of its
  protected object.
- **Proposal:** see the table.

### Good

- The same program text works for both compilers on all four families, with no change in the packages.
- With `-Wl,--gc-sections` the packages add nothing that a program does not use.
