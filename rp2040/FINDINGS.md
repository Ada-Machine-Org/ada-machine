<!-- SPDX-License-Identifier: Apache-2.0 -->

# Findings: RP2040 and RP2350

Drivers in `rp2040/src` for both chips: UART with and without its interrupt, I2C, SPI, any DMA channel, UART and SPI
with DMA, pins and resets. What the words wrong, awkward and good mean is in [FINDINGS.md](../FINDINGS.md).

The packages: `rp_pac` 2027.01.002; the same demos and proofs also pass with `rp_pac` made from the commit 1abeba0 of
the SVD repository. Compilers: GNAT-LLVM and GNAT GCC; proofs: GNATprove 16.1. The manual for what the
registers do is the text of the registers in the packages (the same text as in the tables of the datasheets) and the
headers of the pico-sdk 2.3.1. We could not download the datasheets here, so the numbers of chapters are from memory.
Nothing ran on a board: the simulator is rp2040js with our own models in `sim.cjs`, and for the RP2350 we only built
and proved.

In short: UART, I2C and SPI are good to work with. One source is right for both chips, and the code is what one would
write by hand. Things that exist many times but are no peripheral of their own (DMA channels, pins) are not: each
needs a `case` with 12 to 30 branches. And GNATprove has messages for each driver that makes an `Instance` itself.

| | Finding | How bad |
|---|---|---|
| Wrong | [GNATprove can't prove the address of a register](#wrong-gnatprove-cant-prove-the-address-of-a-register) | high |
| Awkward | [the default of CHAIN_TO starts channel 0](#awkward-the-default-of-chain_to-starts-channel-0) | medium |
| Awkward | [no driver for any DMA channel](#awkward-no-driver-for-any-dma-channel) | high |
| Awkward | [no procedure for any pin](#awkward-no-procedure-for-any-pin) | high |
| Awkward | [no atomic set and clear](#awkward-no-atomic-set-and-clear) | high |
| Awkward | [a register in a protected object is a data race](#awkward-a-register-in-a-protected-object-is-a-data-race) | medium |
| Awkward | [no address of a register for the DMA](#awkward-no-address-of-a-register-for-the-dma) | medium |
| Awkward | [an Instance does not know what belongs to it](#awkward-an-instance-does-not-know-what-belongs-to-it) | medium |
| Awkward | [each flag of the I2C has its own type](#awkward-each-flag-of-the-i2c-has-its-own-type) | medium |
| Awkward | [what differs between the two chips](#awkward-what-differs-between-the-two-chips) | low |
| Awkward | [small things](#awkward-small-things) | low |

## Wrong: GNATprove can't prove the address of a register

- **Chip and package:** all; seen with `RP_PAC.UART.Instance`.
- **Wanted:** `package Setting is new RP_PAC.UART.Instance (U.Base + 16#2000#, U.Interrupt_Number);` in a driver that
  is proved.
- **Written:** the same, and a list of messages that the proof accepts (`known` in `family.toml`).
- **Evidence:** one message for each of the 22 registers of each such package:
  `rp_pac-uart.ads:723:07: medium: address in address clause might not be an integral multiple of alignment of object [possible fix: overlaying object should have an Alignment representation clause]`.
  It also comes for a plain register with the constant address `16#4003_6000#`. With `Alignment => 4` at the object it
  is proved, for a constant address and for `Base + 4` in a generic package. With the wrong address `16#4003_6001#` it
  is not, so the check is a real one. The reason is that the alignment of the type is not known to GNATprove in a
  project for this chip: in a project for the computer, where it knows the representation of the data, all 22 are
  proved.
- **How bad:** high for SPARK: nobody can prove a unit that has such an instance or a register in it. Who only uses
  `UART0` does not see it, because GNATprove does not look into the packages then.
- **Proposal:** svdgen writes `Alignment => N` at each register object, with N = size in bytes, if the address is a
  multiple of it (on the AVR, 276 registers of 16 bits are at odd addresses; there N is 1). The images are the same
  byte for byte. A record type with `Alignment => 4` alone is not enough; we tried it.

## Awkward: the default of CHAIN_TO starts channel 0

- **Chip and package:** both, `RP_PAC.DMA`, `CHn_CTRL_TRIG.CHAIN_TO`.
- **Wanted:** `(EN => True, INCR_READ => True, ..., others => <>)` for a channel that only copies.
- **Written:** also `CHAIN_TO => Bits_4 (Number)`, in each aggregate.
- **Evidence:** the default is 0 for all channels. The text of the field: "Disable by setting CHAIN_TO = _(this
  channel)_", and for the RP2350: "Note this field resets to 0, so channels 1 and above will chain to channel 0 by
  default." Without it, the end of channel 5 starts channel 0 with the addresses of its last transfer, so it writes to
  memory that belongs to somebody else by now. We tried it: `demo_dma` with `(others => <>)` has wrong data after the
  copy with channel 5, and then the processor in the simulator runs into memory that is not there.
- **How bad:** medium. The value is that of the chip, so the package is right. But `others => <>` looks safe, and the
  text for the RP2040 has no such note.
- **Proposal:** take the sentence of the RP2350 into the RP2040, by a patch. The default stays: it is the value after
  a reset. With a generic package for a channel (next finding) the default can't be the number of the channel either,
  since the type is shared.

## Awkward: no driver for any DMA channel

- **Chip and package:** RP2040 and RP2350, `RP_PAC.DMA`.
- **Wanted:** `RP_PAC.DMA.CH (Number).READ_ADDR := From;`, or a generic driver with a channel as its formal package.
- **Written:** four procedures in `src/rp2040/rp_hal-dma_registers.adb`, each with `case Number is` and 12 branches,
  and the same again with 16 branches for the RP2350: 508 lines together.
- **Evidence:** the registers are `CH0_READ_ADDR` ... `CH11_READ_ADDR`, each an object. They can't be parameters of a
  generic driver: `cannot instantiate nonvolatile formal "Read_Addr" of mode in out with volatile object actual (RM
  C.6(12))`.
- **How bad:** high for the one who writes it: 500 lines that say nothing. Nothing for the program: `Number` is a
  constant in each instance, so the compiler keeps one branch.
- **Proposal:** a patch that makes a cluster `CH%s` with the distance 0x40 (12 and 16 times), and svdgen writes an
  array of records for it. Better for drivers: a generic package for one element of the cluster, as for equal
  peripherals, `CH_Instance (Base, Number)`. Then a driver takes `with package C is new RP_PAC.DMA.CH_Instance (<>);`
  and the channels stay independent for SPARK, which an array does not give. The slices of the PWM (`CHn_`) and the
  state machines of the PIO (`SMn_`) have the same problem.

## Awkward: no procedure for any pin

- **Chip and package:** both, `RP_PAC.IO_BANK0` and `RP_PAC.PADS_BANK0`.
- **Wanted:** `IO_BANK0.GPIO (Pin).CTRL := (FUNCSEL => UART, others => <>); PADS_BANK0.GPIO (Pin) := Pad;`
- **Written:** `case Pin is` with 30 branches (`src/rp_hal-pins.adb`), each with a conversion from a number.
- **Evidence:** each pin has its own type, `GPIO7_CTRL_Register_FUNCSEL_Field`, because the names of the values have
  the number of the peripheral in them: `uart1_tx`, `spi0_sclk`. So the same number 2 has a name for each pin. The
  pads all have the type `GPIO0_Register` and follow each other, but are single objects.
- **How bad:** high. Each driver needs pins. And there is a cost: `Connect` has 440 bytes (LLVM) and 636 bytes (GCC).
  The two writes alone, with arrays, have 72 and 44 bytes. (`Connect` also releases two resets and makes the value for
  the pad, so the difference is a bit smaller than it looks.)
- **Proposal:** a patch with one type for `FUNCSEL` of all pins and names for what the number means everywhere: `SPI`
  = 1, `UART` = 2, `I2C` = 3, `PWM` = 4, `SIO` = 5, `PIO0` = 6, `PIO1` = 7, on the RP2350 also `PIO2` = 8, and 31 for
  no function. The other numbers mean other things on each pin and each chip, and can stay numbers. Then a cluster
  `GPIO%s` with STATUS and CTRL, and an array for the pads. What a pin can be (UART0 TX on 0, 12, 16, 28) gets lost in
  the types then, but it can stay in the comments. We compared these names for both chips with the rules in
  `RP_HAL.Pins`: all 240 agree.

## Awkward: no atomic set and clear

- **Chip and package:** both, all peripherals except SIO. Each register is there again at +0x1000 (xor), +0x2000 (set)
  and +0x3000 (clear), chapter 2.1.2.
- **Wanted:** `UART0_Set.UARTIMSC := (TXIM => True, others => <>);`, one write that no interrupt can disturb.
- **Written:** for a peripheral with an `Instance`, the driver makes the package itself: `package Setting is new
  RP_PAC.UART.Instance (U.Base + 16#2000#, U.Interrupt_Number);`. This works well: one write without reading, for each
  register of the peripheral. For RESETS, DMA, IO_BANK0 and PADS_BANK0 there is no `Instance`, so there is no way
  without an address of our own. There the drivers read, change and write, and two tasks must not do that at the same
  time (`RP_HAL.Resets`).
- **Evidence:** machine code of `Setting.UARTIMSC := (TXIM => True, others => <>)`: `ldr r0, =0x40036038; movs r1,
  #32; str r1, [r0]`. But `others => <>` is a trap here, because it means the values after a reset and not zero: `(LBE
  => True, others => <>)` for `UARTCR` writes 0x380, so it also sets TXE and RXE. For RESETS it writes 0x1FFFFFF and
  would release all peripherals. And `(UART0 => True, others => False)` is not legal: `components in "others" choice
  must have same type`, because of `Reserved_25 : Bits_7`. With that component by name it is: `(UART0 => True,
  Reserved_25 => 0, others => False)` compiles, also in SPARK.
- **How bad:** high. This is how the chip wants to be used, and RESETS is used by each driver.
- **Proposal:** two parts. First, an `Instance` also for a peripheral that is there only once (or an option for it),
  so that the trick works everywhere. With renamings in the plain package, no program breaks. Second, a sentence in
  the README of svdgen about `others` at these addresses. A constant with only zeros for each register type would be
  nice, but is not needed.

## Awkward: a register in a protected object is a data race

- **Chip and package:** all; seen with `RP_PAC.UART`.
- **Wanted:** a protected object with the interrupt handler, which alone uses the registers of its UART, without
  messages.
- **Written:** that, and a list of messages that the proof accepts.
- **Evidence:** GNATprove for the main program: `high: possible data race when accessing variable
  "rp_pac.uart.uart0.uartdr"`, `task "demo_interrupt" accesses ...`, `task "interrupt_board.console.port" accesses
  ...`. There is none: both are operations of the same protected object. SPARK wants `Part_Of => Port` at the
  variable, which a package of somebody else can't have, or an atomic object. `Volatile_Full_Access` is not atomic for
  SPARK. With `Atomic, Full_Access_Only` instead, the message is gone.
- **How bad:** medium. Each driver with an interrupt has it, and the list of accepted messages could hide a real one.
- **Proposal:** no `Atomic`. GCC makes the same code for both, we compared four accesses on both chips. But LLVM adds
  barriers: on the RP2040 a `dmb` before and after each write and after each read (4 bytes each), on the RP2350 `stl`
  and `lda`. And it would hide a real race too: to change one component stays a read and a write. So: leave it as it
  is, and say in the README of svdgen which messages to expect and why. `hal.py` has a small check of its own for the
  worst case, `only_protected`.

## Awkward: no address of a register for the DMA

- **Chip and package:** both, `RP_PAC.UART.Instance`, `RP_PAC.SPI.Instance`.
- **Wanted:** `Channel.Send (Data, To_Register => U.UARTDR_Address, ...);`
- **Written:** a function with `U.UARTDR'Address` and `SPARK_Mode => Off`.
- **Evidence:** SPARK allows `'Address` only to place an object. `U.Base` is there, but `U.Base + 0` is a number of
  our own for the place of the register.
- **How bad:** medium. Each driver with DMA leaves SPARK at this place.
- **Proposal:** constants in `Instance`, `UARTDR_Address : constant Integer_Address := Base + 16#0#;`, as svdgen
  writes them for a device behind a bus. They cost nothing if nobody uses them.

## Awkward: an Instance does not know what belongs to it

- **Chip and package:** both, `UART`, `SPI`, `I2C`.
- **Wanted:** a driver that gets `UART1` and then releases the right reset, takes the right DMA request and checks the
  pins.
- **Written:** `Number : constant Unit_Number := (if U.Interrupt = Interrupts.UART0_IRQ then 0 else 1);`, and then `if
  Number = 0 then Resets.UART0 else Resets.UART1`, and the same for `TREQ_SEL_UART0_TX`.
- **Evidence:** `Instance` has `Base` and `Interrupt_Number` and nothing else. And the two registers RESET and
  RESET_DONE have the same bits but two types, because their values after a reset differ, so each needs its own `case`
  (`rp_hal-resets.adb`).
- **How bad:** medium. It works, because each instance has its own interrupt. With a third UART, the `else` would be
  wrong and no compiler would say so.
- **Proposal:** a constant in `Instance` with the number or the name of the peripheral. For RESETS a patch that gives
  RESET, WDSEL and RESET_DONE one array of Boolean, or one type.

## Awkward: each flag of the I2C has its own type

- **Chip and package:** both, `RP_PAC.I2C`.
- **Wanted:** `if Flags.TX_ABRT then`, and `STOP => Stop and I = Data'Last`.
- **Written:** `if Flags.TX_ABRT = ACTIVE then`, and `STOP => (if Stop and I = Data'Last then ENABLE else DISABLE)`.
  For nine flags nine `use type` clauses.
- **Evidence:** the package has 87 enumeration types, nearly all for one bit. The names for the value 1 are `ACTIVE`,
  `ENABLED`, `ENABLE`, `NOT_EMPTY`, `NOT_FULL`, `ABRT_LOST_GENERATED`, `ABRT_TXDATA_NOACK_GENERATED`. For the masks of
  the interrupts they say the opposite of what one thinks: `IC_INTR_MASK.M_RX_UNDER` has `ENABLED` = 0, "interrupt is
  masked", and `DISABLED` = 1. In `RP_PAC.UART` and `RP_PAC.SPI`, flags are Boolean.
- **How bad:** medium. The wrong name for a mask costs somebody a day.
- **Proposal:** a patch that removes the names for fields of one bit in I2C, so that they are Boolean as in the other
  peripherals. At least for `IC_INTR_MASK`. Names stay where 0 and 1 are two different things: `CMD` (`READ`,
  `WRITE`).

## Awkward: what differs between the two chips

- **Wanted:** one source for both chips.
- **Written:** two small units for each chip (`src/rp2040`, `src/rp2350`).
- **Evidence:**

  | What | RP2040 | RP2350 |
  |---|---|---|
  | registers of SIO, and of PPB | in `RP_PAC.SIO` | in the instance `RP_PAC.SIO.SIO` (there is also `SIO_NS`) |
  | `GPIO_OUT_SET` | a record with 30 bits | `Bits_32` |
  | `CHn_TRANS_COUNT` | `Bits_32` | a record with `COUNT` and `MODE` |
  | pad | | also `ISO`, True after a reset: `others => <>` cuts the pad off |

- **How bad:** low. The last two are differences of the chips. The compiler finds all of them but the last: the value
  for the pad from an RP2040 driver compiles for the RP2350, and then the pin does nothing.
- **Proposal:** none for the chips. An `Instance` for each peripheral (see above) would remove the first one. A note
  at `ISO` that its default cuts the pad off would help.

## Awkward: small things

- `CHn_AL1_CTRL`, `AL2_CTRL` and `AL3_CTRL` are `Bits_32`, although they are the same register as `CHn_CTRL_TRIG`. A
  driver that starts a channel over its address needs a conversion. Proposal: a patch that gives them the type of
  `CTRL_TRIG`.
- The registers `IC_CLR_*` are cleared by reading. In Ada this is a constant that nobody uses, with `pragma
  Unreferenced`. Nothing to change.
- A package with the name of its only content hides it: in a unit `RP_HAL.Resets`, `use RP_PAC;` does not make
  `RESETS` visible. `package Registers renames RP_PAC.RESETS;` helps.
- GNATprove says `this interrupt might be reserved` for each handler. The runtime does not say which ones are; this is
  not a matter of the packages.

## Good

- `RP_PAC.UART`, `SPI` and `I2C` fit both chips without a change, only the base and the number of the interrupt
  differ. All drivers but the two units named above have one source.
- The formal package: `with package U is new RP_PAC.UART.Instance (<>);` gives a driver all registers, `U.Base` and
  `U.Interrupt`. A driver for the second UART is one line.
- `Attach_Handler => Interrupt_ID (U.Interrupt)`: the handler can't belong to another peripheral.
- Names for the requests: `TREQ_SEL_UART0_TX` is 20 on the RP2040 and 28 on the RP2350. The driver does not notice.
- The code is as if written by hand. For the RP2040, `UARTCR := (UARTEN => True, TXE => True, others => <>)` is two
  loads of constants and one `str`, with both compilers. `UARTCR.LBE := True` is `ldr`, `orrs`, `str`. A copy with two
  changed fields is one `ldr` and one `str` with both compilers. GCC needs four instructions more for it than
  necessary, because it puts the two halves of the register together again; this is the compiler and not the package.
- `UARTDR` with its errors is one record, and one read takes the byte and its errors together.
- `Effective_Reads` at the FIFOs and the registers that are cleared by reading: GNATprove knows that a read changes
  them.
- The comments with the text of the manual answer most questions, for example that `ABORT` only works if `ENABLE` is
  set already.
- SIO has registers to set and to clear one pin, with the same form as the others.

## What was checked

- The demos for the RP2040 in `family.toml` ran in rp2040js 1.4.4, with GNAT-LLVM and with GCC. The models of the
  UART, of the devices on I2C and SPI, and of the resets are ours (`sim.cjs`). They report an access to a peripheral
  in reset, a wrong pin, a wrong order and lost bytes. They can't find a wrong understanding of the manual.
- The demos for the RP2350 are only built, with both compilers: there is no simulator for it here.
- GNATprove proves the drivers for both chips and the demos for the RP2040. Exceptions: the messages above, and the
  parts outside of SPARK, which need an address or which a DMA writes to (`DMA_Memory`, `Copy`, the two
  `Data_Register` and `SPI_DMA.Transfer`).
- Not tested: a real board, the errata, two cores, and a second controller on the I2C bus.
