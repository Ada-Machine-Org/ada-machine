<!-- SPDX-License-Identifier: Apache-2.0 -->

# Findings: AVR

Drivers in `avr/src` for the ATmega328P and the ATmega2560: UART with and without interrupts, I2C, SPI, a pin and a
timer of 16 bits. And a UART for the ATmega4809. What the words wrong, awkward and good mean is in
[FINDINGS.md](../FINDINGS.md).

The packages: `avr_pac` made from the commit 1abeba0 of the SVD repository, where `UBRR` is a record on all chips.
This is not released yet, and the drivers for the ATmega328P and 2560 do not compile with 2027.01.002. Numbers of
chips are counted over all chips of 2027.01.002. All pages and chapters are from the data sheets DS40002061A
(ATmega328P), DS40002211A (ATmega2560) and DS40002015B (megaAVR 0).

In short: one source for all USARTs of several chips works well, and a register access costs no more than by hand.
What hurts is that the same field has another type on another chip, that a chip with one TWI or SPI has no `Instance`
for it, and that side effects of registers are not described.

| | Finding | How bad |
|---|---|---|
| Wrong | [the same field has different types](#wrong-the-same-field-has-different-types) | high |
| Wrong | [nothing says that a read changes something](#wrong-nothing-says-that-a-read-changes-something) | medium |
| Wrong | [nothing says that writing 1 clears](#wrong-nothing-says-that-writing-1-clears) | medium |
| Wrong | [the values after a reset are missing](#wrong-the-values-after-a-reset-are-missing) | medium |
| Awkward | [no Instance if the chip has only one](#awkward-no-instance-if-the-chip-has-only-one) | high |
| Awkward | [a register in a protected object is a data race](#awkward-a-register-in-a-protected-object-is-a-data-race) | medium |
| Awkward | [only one timer of 16 bits has an Instance](#awkward-only-one-timer-of-16-bits-has-an-instance) | medium |
| Awkward | [the status of the TWI has no names](#awkward-the-status-of-the-twi-has-no-names) | medium |
| Awkward | [a register of 16 bits from an aggregate](#awkward-a-register-of-16-bits-from-an-aggregate) | medium |
| Awkward | [fields without names for the values](#awkward-fields-without-names-for-the-values) | low |
| Awkward | [a byte to a register](#awkward-a-byte-to-a-register) | low |
| Awkward | [an interrupt without tasks](#awkward-an-interrupt-without-tasks) | low |
| Awkward | [small things](#awkward-small-things) | low |

## Wrong: the same field has different types

- **Chip and package:** `AVR_PAC.SPI`, `USART`, `TC16` and `TC8` of many chips.
- **Wanted:** one SPI driver with `Control.SPR := Rate;`
- **Written:** `SPR` has `Bits_2` on the ATmega2560 and an enumeration on the ATmega328P. No name and no number is
  right for both. So the driver makes the register from a byte, with `Ada.Unchecked_Conversion` and one more type
  (`avr_hal-spi.adb`). This is still so in 1abeba0.
- **Evidence:** all chips compared:

  | Field | Types (number of chips) |
  |---|---|
  | `SPCR.SPR` | `Bits_2` (108); `FOSC_4_FOSC_2_SPI2X_0_1` ... (6); `FCL_4` ... (4); `FOSC_2_OR_FOSC_4` ... (3: ATmega328, 328P, 328PB) |
  | `SPCR.CPOL`, `SPCR.CPHA` | `Boolean` (120); enumeration (7: ATmegaRFA1 and RFR2) |
  | `UCSRC.UMSEL` | `UMSEL_Field`, a number of 2 bits (54); `UMSEL_Field`, an enumeration (52); `Bits_2` (3) |
  | `UCSRC.UCPOL` | `Boolean` (102); enumeration (7) |
  | `UCSRC.UPM`, `USBS` | `UPM_Field`, `USBS_Field` (106); `Bits_2`, `Boolean` (3: ATmega8U2, 16U2, 32U2) |
  | `TCCRA.COMA`, `COMB`, `COMC` | `Bits_2`; enumeration (7) |
  | `TCCRB.CS` | other names for the same values on the ATmegaRFA1 and RFR2 |
  | `UBRRH` | `Bits_8` (14); `UBRRH_Register` (5) |

- **How bad:** high. A general package promises one driver for many chips. The compiler finds the difference, but only
  when somebody builds for the other chip. And a type that changes later breaks the drivers.
- **Proposal:** the same as for `UBRR`: patches that give a field the same type and the same names on all chips, and a
  test in CI that compares the general packages of all chips. First `SPR`, because it stops a driver for the two most
  used chips. For `SPR`, `Bits_2` is the better type: what a value means depends on `SPI2X`, so the names must be
  wrong for one half (`FOSC_2_OR_FOSC_4`).

## Wrong: nothing says that a read changes something

- **Chip and package:** `USART.UDR`, `SPI.SPDR` of all ATmega; `USART.RXDATAL` of the ATmega4809.
- **Wanted:** SPARK knows that reading `UDR` takes a byte away, as the README of svdgen says of a FIFO.
- **Written:** comments in the driver that say why the order of two reads matters.
- **Evidence:** reading `UDR` empties the buffer and clears `RXC` (ATmega328P, chapter 20.7.3), reading `SPDR` after
  `SPSR` clears `SPIF` (19.5.2), reading `RXDATAL` shifts the buffer (megaAVR 0, 22.3). None of the three has
  `Effective_Reads`, because no SVD for the AVR has a `readAction`. No file of `avr_pac` contains the aspect;
  `rp_pac`, `samd_pac` and `stm32_pac` have it for some registers.
- **How bad:** medium. The code is right, but GNATprove does not see a read that is missing or one too many, and a
  function that reads `UDR` would be accepted without a word.
- **Proposal:** patches with `readAction: modify` for the data registers of USART, SPI and USI, and
  `RXDATAL`/`RXDATAH` and `DATA` of the newer chips. We tried it in a copy of the package: the drivers still prove.

## Wrong: nothing says that writing 1 clears

- **Chip and package:** `USART.UCSRA.TXC`, `TWI.TWCR.TWINT`, `TC16.TIFR`, `PORT.PIN` of all ATmega; `STATUS` and
  `INTFLAGS` of the ATmega4809.
- **Wanted:** `U.UCSRA.U2X := True;`, or a hint that this does more than it says.
- **Written:** always the whole register, `(TXC => True, U2X => State.U2X, MPCM => State.MPCM, others => <>)`.
- **Evidence:** the change of one component reads the register and writes it back. If `TXC` was set, this clears it,
  and it writes `FE`, `DOR` and `UPE` back, which must be written as 0 (ATmega328P, chapter 20.11.2). The same with
  `TWCR.TWEA := True`: it clears `TWINT`, and so starts the next step on the bus. `P.PIN := P.PIN or 8` toggles each
  pin that is high. In the package, these fields look like all others. The SVDs have no `modifiedWriteValues`.
- **How bad:** medium: the error compiles, proves, and mostly works.
- **Proposal:** patches with `modifiedWriteValues: oneToClear` (`oneToToggle` for `PIN`), and a comment that svdgen
  writes at such a field: "Writing 1 clears it. Assign the whole register, not one component."

## Wrong: the values after a reset are missing

- **Chip and package:** all registers of the ATmega328P, 328PB, 1284P and 2560.
- **Wanted:** `U.UCSRC := (UPM => 2, others => <>);` for 8 bits and even parity, because 8 bits is the value after a
  reset.
- **Written:** `UCSZ => 3` always, and nothing in the drivers trusts a default value.
- **Evidence:** 161 of the 208 SVDs for the AVR have no `<resetValue>` at all, these too, and the default of every
  component is 0 or `False`. For `UCSRC` the data sheet says 2#0000_0110# (ATmega328P, chapter 20.11.4), for `UCSRA`
  2#0010_0000#. So `others => <>` gives 5 bits for each character. The SVD of the ATmega4809 has the values, and there
  `U.CTRLC := (others => <>)` is right: `CHSIZE` has the default 3. A reader of one package expects the same of the
  other.
- **How bad:** medium: it compiles and proves, and the UART sends 5 bits.
- **Proposal:** first a comment that svdgen writes into each package of such a chip: "The SVD has no values after a
  reset. All defaults are 0." Then patches for the registers that are not 0 after a reset; there are few.

## Awkward: no Instance if the chip has only one

- **Chip and package:** `AVR_PAC.TWI` and `AVR_PAC.SPI`.
- **Wanted:** `generic with package T is new AVR_PAC.TWI.Instance (<>);`, as for the USART.
- **Written:** a driver that uses `AVR_PAC.TWI` itself.
- **Evidence:** only the ATmega324PB and 328PB have an `Instance`. 71 of 73 chips with a TWI and 125 of 127 with an
  SPI have the registers directly in the package. Compiled for the ATmega328PB, the drivers stop with `"TWSR" not
  declared in "TWI"` and `"SPSR" not declared in "SPI"`. So no source works for the ATmega328P and its successor
  328PB. 20 of 132 chips with a USART have the same problem.
- **How bad:** high for a library: two sources for one driver, or a file for each group of chips.
- **Proposal:** always write an `Instance`, and for a single peripheral one instance with its name, as `TWI0` or
  `TWI`, and renamings of its registers in the plain package. Then the programs that exist still compile, and we
  compared their images: they are the same byte for byte. So this can also come after the next release.

## Awkward: a register in a protected object is a data race

- **Chip and package:** ATmega2560 and all others, `AVR_PAC.USART`; the same for each register that a handler and a
  task use.
- **Wanted:** a protected object that alone uses the registers of its USART, without a message of GNATprove.
- **Written:** this, and a list of messages that we accept (`known` in `family.toml`).
- **Evidence:** `high: possible data race when accessing variable "avr_pac.usart.usart1.ucsrb"` for the main program.
  For SPARK a register is not a synchronized object, because it is `Volatile_Full_Access` and not `Atomic`, and a
  variable of another package can't be `Part_Of` a protected object. In a first version, two handlers (RX and UDRE)
  also gave this message for `UDR`. With one handler for both interrupts, which has two `Attach_Handler`, that one is
  gone. With `Atomic, Full_Access_Only` in place of `Volatile_Full_Access`, all messages are gone, but GNAT-LLVM then
  protects each access with `in r0, SREG`, `cli`, `out SREG, r0`, also for one byte: 1482 bytes and not 1246 for
  `size_hal`. And `U.UCSRB.UDRIE := True` stays a read and a write, so a real race would be hidden.
- **How bad:** medium. The code is right, but the list of accepted messages also hides a real race. `hal.py` therefore
  has a small check of its own, `only_protected`.
- **Proposal:** no change of the aspects. The README of svdgen should say which messages to expect and why, and that
  one handler for all interrupts of a peripheral avoids some of them.

## Awkward: only one timer of 16 bits has an Instance

- **Chip and package:** `AVR_PAC.TC16` of the ATmega2560 and about 35 others with several such timers.
- **Wanted:** `package Clock is new AVR_HAL.Stopwatch (AVR_PAC.TC16.TC3);`
- **Written:** only `TC1` is possible. `TC3`, `TC4` and `TC5` have only the packages with the names of the data sheet.
- **Evidence:** the timers are the same, but `TIFR` and `TIMSK` lie at another distance from the other registers:
  `TIFR1` 16#36# and `TCCR1A` 16#80#, `TIFR3` 16#38# and `TCCR3A` 16#90#. One base address is not enough.
- **How bad:** medium. These timers are what one buys an ATmega2560 for.
- **Proposal:** more than one base as formal parameters of `Instance`, for each group of registers with a constant
  distance. Or one address for each register in this case.

## Awkward: the status of the TWI has no names

- **Chip and package:** `AVR_PAC.TWI`, all ATmega.
- **Wanted:** `case State.TWS is when Started => ...`
- **Written:** a field `TWS7_3` of type `Bits_5`, and twelve constants in the driver, as `Write_Refused : constant
  Bits_5 := Bits_5 (16#20# / 8);`.
- **Evidence:** tables 22-2 to 22-6 of the ATmega328P give the status as the value of the whole register, 16#08# to
  16#F8#. The field has only the upper 5 bits, so each number must be divided by 8.
- **How bad:** medium: every driver needs this table, and everyone copies it anew.
- **Proposal:** a patch that names the field `TWS` and gives names to its values. It would also be right for slaves.
  This changes a name, so it is for before the release, or never.

## Awkward: a register of 16 bits from an aggregate

- **Chip and package:** `USART.UBRR` as a record, all chips.
- **Wanted:** `U.UBRR := (UBRR => 103, others => <>);`
- **Written:** a constant with this aggregate, and `U.UBRR := Rate;`
- **Evidence:** the high byte must be written first, because the low one starts the new baud rate (ATmega328P, chapter
  20.11.5). From a constant both compilers do so. From the aggregate itself not:

  | | GNAT-LLVM | GNAT with GCC |
  |---|---|---|
  | constant | `sts 0xc5`, `sts 0xc4` | `sts 0xc5`, `sts 0xc4` |
  | aggregate | reads both, writes both, reads and writes 0xc5 again | writes 0xc4, then changes 0xc5 twice |

- **How bad:** medium. The README of svdgen says it, and after a reset it does no harm, because the high bits are 0.
  But the line that everybody writes first is the wrong one. `hello.adb` in this directory also had it.
- **Proposal:** nothing for the record itself: that `UBRR` has 12 bits now is good, and the constraint is checked. In
  the examples, always use the form with the constant. The object is only `Volatile`, because an AVR cannot access 16
  bits at once, so the compilers may do this. svdgen could write the rule as a comment at each record that is wider
  than the bus: "assign a constant or a variable, not an aggregate or a component". And the notes of the release
  should name it, because `UBRR` was a number before.

## Awkward: fields without names for the values

- `UCSRC.UCSZ => 3` means 8 bits. There are no names, and the third bit, `UCSZ2`, is in `UCSRB`.
- The mode of a timer is in two fields, `WGM1_0` in `TCCRA` and `WGM3_2` in `TCCRB`, without names.
- The enumerations have names such as `V1_BIT`, `V4` (`TWPS`) and `RUNNING_CLK_8` (`CS`), because a name cannot begin
  with a digit. That is clear enough.
- **How bad:** low. **Proposal:** names for `UCSZ`, because each program needs it.

## Awkward: a byte to a register

- **Wanted:** `Ada.Unchecked_Conversion (Bits_8, SPCR_Register)`.
- **Written:** `type Control_Byte is new SPCR_Register with Alignment => 1;`, and a conversion to this type.
- **Evidence:** GNATprove: `alignment of source type of unchecked conversion might not be an integral multiple of
  alignment of target type`. The same as in mode `remote`, now in mode `pac`.
- **How bad:** low, because with uniform fields nobody needs the conversion.
- **Proposal:** an `Alignment` for each record type, equal to its size in bytes (1 on the AVR).

## Awkward: an interrupt without tasks

- **Wanted:** a handler for `U.RX_Interrupt` in the runtime `light`, which has no protected handlers.
- **Written:** not possible in a generic. `Attach_Handler` with the number of the `Instance` needs `light_tasking`.
- **Evidence:** without tasks, a handler is a procedure with `External_Name => "__vector_25"`, and the compiler wants
  a static string: `entity for aspect "Export" must be a static expression`. A number cannot become one. A formal
  parameter of a generic is not static either, so a name in the `Instance` would not help.
- **How bad:** low: the program can write the procedure itself and call the driver.
- **Proposal:** none for the packages.

## Awkward: small things

- `use AVR_PAC;` shows the operators of `Bits_5`, but not those of `Bits_8` and `Bits_16`, because they are subtypes
  of `Interfaces`. The driver needs `use type Interfaces.Unsigned_8;` also.
- The port of the ATmega4809 has `OUT_K` and `IN_K`, because `out` and `in` are words of Ada. Good enough, but nobody
  finds them without a look into the file.

## Not the packages

- `Ada.Interrupts.Is_Reserved` of the runtime has no contract. So GNATprove says `this interrupt might be reserved`
  for each handler, also with a name from `Ada.Interrupts.Names`. A postcondition or an expression function would do.
- The simulated ATmega2560 needs about 6000 cycles for each byte that `AVR_HAL.Buffered_Serial` sends and receives,
  most of them in the kernel. At 16 MHz, 19200 baud in both directions are possible, and at 38400 baud bytes get lost.
  An entry with a barrier is expensive on an AVR.

## Good

- **The code is the same as by hand.** ATmega328P, `-Os`, both compilers:

  | Ada | Code |
  |---|---|
  | `U.UCSRB := (TXEN \| RXEN => True, others => <>);` | `ldi r24, 0x18`; `sts 0xc1, r24` |
  | `U.UCSRB.UDRIE := True;` | `lds r24, 0xc1`; `ori r24, 0x20`; `sts 0xc1, r24` |
  | `P.PORT := Old or Mask;`, with `Old` a copy of `P.PORT`, in `AVR_HAL.Pin` for a port below 16#40# | `sbi 0x05, 5` |

  Also through two levels of generics. With GNAT-LLVM the version by hand was even worse if its objects were local to
  a procedure, because it stored their addresses on the stack.
- **The size of a program.** The identification of the BME280 over I2C, and a line of text. `size_plain` has only
  addresses, `size_hal` the drivers, which also check each status, and end a transfer after an error:

  | Code, in bytes | GNAT-LLVM | GNAT with GCC |
  |---|---|---|
  | `size_plain` | 881 | 699 |
  | `size_hal` | 1246 | 1023 |
  | `size_hal`, with the checks that GNATprove has shown to be unnecessary | 1934 | not measured |

  (Measured with the packages of the commit d5cbab1.) The drivers cost 324 to 365 bytes, the packages nothing.
  `Configure` must be `Inline_Always`. With `Inline` only, GNAT-LLVM called it and divided with 32 bits at run time:
  900 bytes more.
- **One driver for all USARTs**, with one parameter: `new AVR_HAL.Serial (AVR_PAC.USART.USART3)`. The same source runs
  on the ATmega328P and 2560, and the compiler also accepts it for the 1284P and 328PB.
- **The interrupts belong to the Instance.** `Attach_Handler => U.RX_Interrupt` works in a generic, so a driver cannot
  take the interrupt of another USART.
- **`UBRR` as a record** is the right decision: one type for all, and a divider over 4095 is an error, not a wrong
  baud rate.
- **The records are good to read**: the names are those of the data sheet, and `others => <>` keeps a line short.
- **Proofs**: all drivers are in SPARK, without `Assume` or `Annotate`, and without `SPARK_Mode => Off`. For races on
  the registers of `AVR_HAL.Buffered_Serial`, the proof says nothing: see above.
- **`AVR_PAC.PORT`** is the same on all 204 chips that have it.
- **Both compilers** take the same source for all demos.

## What was checked

- The demos in `family.toml` ran in simavr 1.6, with GNAT-LLVM and with GCC. simavr does not model everything: our own
  checks in `sim.c` look at pins, at the order of the steps on the bus and at the time for a byte. SS that ends the
  role as controller is not simulated; the demo `spi_errors` clears the bit itself. The demo for the ATmega4809 only
  runs with a model of its USART in Python.
- GNATprove proves the drivers for the ATmega328P, the 2560 and the 4809, and the demos. Exceptions: the list above.
- Not tested: a real board, and a second controller on the I2C bus.
