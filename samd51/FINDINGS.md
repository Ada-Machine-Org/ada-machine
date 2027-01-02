<!-- SPDX-License-Identifier: Apache-2.0 -->

# Findings: SAMD51 and SAMD21

Package: `samd_pac` 2027.1.2 (SVD repository 2027.01.002), devices `atsamd51j19a` and `atsamd21j18a`. The same demos
and proofs also pass with the package made from the commit 1abeba0. "Both" in a
title means both chips. The data sheets are DS60001507N (SAM D5x/E5x) and DS40001882L (SAM D21/DA1). The errata
sheets are not checked: we could not download that of the SAM D5x/E5x. Nothing ran on a real board.

We found no wrong address, field or reset value in the registers that the drivers use.

| Finding | Kind | How bad |
|---|---|---|
| [the channels of the DMAC have no index](#awkward-samd51-the-channels-of-the-dmac-have-no-index) | awkward | high |
| [the small register of CLKCTRL.ID is missing](#wrong-samd21-clkctrl-genctrl-and-gendiv-cant-be-read-for-a-chosen-id) | wrong | medium |
| [nothing connects an instance with its clocks and DMA triggers](#awkward-both-nothing-connects-an-instance-with-its-clocks-and-triggers) | awkward | medium |
| [no type for the DMA descriptor](#awkward-both-no-type-for-the-descriptor-of-the-dmac) | awkward | medium |
| [no address of a register in SPARK](#awkward-both-no-address-of-a-register-in-spark) | awkward | medium |
| [GCC: 26 instructions for the write of an array element](#awkward-both-gcc-makes-much-code-for-an-aggregate-to-an-array-element) | awkward | medium |
| [names and comments of the interrupts of a SERCOM](#awkward-samd51-the-interrupts-of-a-sercom-dont-say-what-they-are-for) | awkward | medium |
| [the same field has other types on both chips](#awkward-both-the-same-register-has-other-types-on-the-other-chip) | awkward | medium |
| [names of TXPO and DOPO](#awkward-both-names-of-txpo-and-dopo-lead-to-the-wrong-pad) | awkward | medium |
| [32 Booleans instead of an array](#awkward-both-32-booleans-instead-of-an-array) | awkward | low |
| [a register in a protected object is a data race](#awkward-both-a-register-in-a-protected-object-is-a-data-race-for-gnatprove) | awkward | medium |
| [smaller ones](#awkward-smaller-ones) | awkward | low |

## Wrong

### Wrong: SAMD21: CLKCTRL, GENCTRL and GENDIV can't be read for a chosen ID

- **Wanted:** read the configuration of one generic clock: write `ID`, then read the register. So a driver can turn a
  channel off and keep its `GEN` until it is off, as chapter 15.6.3.3 wants it.
- **Written:** `GCLK.CLKCTRL := (ID => N, GEN => GCLK.GEN_GCLK0, others => <>);`, which turns the channel off and
  changes `GEN` with the same write.
- **Evidence:** chapter 15.6.4.1 says: "Do an 8-bit write of the i value to GENCTRL.ID", then "Read the value of
  GENCTRL". The package has only the whole registers, `CLKCTRL` with 16 bits and `Volatile_Full_Access`. A write of
  16 bits is a new configuration for the channel, not a choice. EVSYS has the same (`USER`, `CHANNEL`: "using a, 8-bit
  write").
- **How bad:** medium. Without an own address such a driver is not possible.
- **Proposal:** in the SVD patch, add registers of 8 bits at the same offsets, as alternate registers: `CLKCTRL_ID`,
  `GENCTRL_ID`, `GENDIV_ID`, and those of EVSYS.

## Awkward

### Awkward: SAMD51: the channels of the DMAC have no index

- **Wanted:** `DMAC.CHANNEL (N).CHCTRLA := (ENABLE => True, TRIGSRC => T, others => <>);` for a channel that the
  caller chooses, or a generic driver with one channel as its parameter.
- **Written:** three procedures with a case statement of 32 lines each, one for each register and direction. That is
  why `src/atsamd51j19a/samd_hal-dma_channels.adb` has 400 lines, and that for the SAMD21, which has one window for
  all channels, has 80.
- **Evidence:** the package has `CHANNEL0_CHCTRLA` to `CHANNEL31_CHCTRLA`. The types are the same (subtypes of those
  of channel 0), but the objects are 32 variables. A generic formal object is no way out. Both the compiler and
  GNATprove say:
  `cannot instantiate nonvolatile formal "CHCTRLA" of mode in out with volatile object actual (RM C.6(12))`. The unit
  has 1539 bytes of code with GNAT-LLVM and 1207 with GCC, both with -O2. One case statement alone has 544 and 316.
- **How bad:** high for the DMAC, which is not usable with a number without this. The same for the two groups of PORT,
  where each operation needs a case statement with two parts.
- **Proposal:** svdgen writes a generic package for one element of a cluster with `<dim>`, `CHANNEL_Instance`, with
  one instance for each channel, for `with package C is new DMAC.CHANNEL_Instance (<>)`. We tried it: 5 to 6
  instructions for a write with both compilers, and the channels are different objects for SPARK. The number must be
  known to the compiler, as in all our drivers. For a number at run time there is an array of records, as a second
  view. We tried it in a copy of the package, too:

  ```ada
  type CHCTRLA_Element is new CHANNEL0_CHCTRLA_Register with Volatile_Full_Access;
  ...
  type CHANNEL_Cluster is record
     CHCTRLA   : CHCTRLA_Element;
     CHCTRLB   : CHCTRLB_Element;
     CHINTFLAG : CHINTFLAG_Element;
     CHSTATUS  : CHSTATUS_Element;
  end record with Volatile, Size => 128, Object_Size => 128;
  type CHANNEL_Array is array (0 .. 31) of CHANNEL_Cluster with Component_Size => 128;
  CHANNEL : CHANNEL_Array with Volatile, Import, Async_Readers, Async_Writers, Effective_Writes, Address => ...;
  ```

  GNAT-LLVM and GCC compile it, GNATprove accepts it, and each access has the full size of its register. With
  GNAT-LLVM, `CHANNEL (N).CHCTRLA := ...` is the address, a shift and one `str`, and
  `CHANNEL (N).CHCTRLA.ENABLE := False` is `ldr`, `bic`, `str`. A driver can also take one channel as a parameter:
  `procedure Clear (C : in out CHANNEL_Cluster)`. The properties `Async_Readers` and so on are then those of the whole
  array, so they must be true for all registers of the cluster. And GCC needs 55 instructions to write an aggregate to
  such an element, GNAT-LLVM 14.

### Awkward: both: nothing connects an instance with its clocks and triggers

- **Wanted:** `package Console is new Serial (SAMD_PAC.SERCOM.SERCOM3)`, and the driver enables its clocks and knows
  its DMA trigger.
- **Written:** the number 3 a second time, `Clocks.Enable_SERCOM (3)` and `DMA_Channels.SERCOM_Transmit (3)`, and two
  tables from the data sheet: the GCLK channels 7, 8, 23, 24, 34, 35 (table 14-9), and the triggers 5 + 2 * N for the
  SAMD51 (chapter 22.8.16) and 2 + 2 * N for the SAMD21 (chapter 20.8.19). Nothing checks that both numbers belong
  together.
- **Evidence:** an instance has only `Base` and the interrupts. `DMAC.TRIGSRC_Field` has one name, `TRIGSRC_DISABLE`.
  `GCLK.PCHCTRL` of the SAMD51 is an array without names for its index; `GCLK.ID_Field` of the SAMD21 has names, such
  as `ID_SERCOM3_CORE`.
- **How bad:** medium. A wrong number gives a driver that does nothing, and no tool finds it.
- **Proposal:** the numbers are in the ATDF files of Microchip, as parameters of each instance (`GCLK_ID_CORE`,
  `DMAC_ID_TX`, `DMAC_ID_RX`). The patch could add them to the SVD as names of `TRIGSRC`, and svdgen could pass them
  to the instance like the numbers of the interrupts. First step without svdgen: the names for `TRIGSRC`.

### Awkward: both: no type for the descriptor of the DMAC

- **Wanted:** `DMAC.Descriptor`.
- **Written:** an own record of 128 bits with a representation clause, from chapter 22.10 of the data sheet.
- **Evidence:** the SVD has registers only, and the descriptor is in memory. The chip writes it back with the same
  layout.
- **How bad:** medium. Each driver for the DMA writes the same record again, and GNATprove can't find a mistake in it.
- **Proposal:** the patch adds a peripheral without an instance, or svdgen gets a list of records for memory. Both
  series have the same descriptor.

### Awkward: both: no address of a register in SPARK

- **Wanted:** give the DMA controller the address of `USART_INT_DATA`, in SPARK.
- **Written:** a procedure with a body outside of SPARK, `U.USART_INT_DATA'Address`.
- **Evidence:** GNATprove:
  `attribute "Address" outside an attribute definition clause is not allowed in SPARK [E0002]`. `U.Base + 16#28#`
  would be in SPARK, but then the driver has its own copy of an offset.
- **How bad:** medium. It is small, but each driver with DMA needs it, and it is the only reason why
  `SAMD_HAL.Serial_DMA` is not in SPARK completely.
- **Proposal:** svdgen writes a constant for the address of a register, as it does in the mode `remote`:
  `USART_INT_DATA_Address : constant System.Address := ...`, or only for registers that a patch names.

### Awkward: both: GCC makes much code for an aggregate to an array element

- **Wanted:** `GCLK.PCHCTRL (24) := (GEN => GCLK.GEN_GCLK1, CHEN => True, others => <>);` as a load of a constant and
  one `str`.
- **Written:** the same. GCC makes good code only for this:

  ```ada
  Value : constant GCLK.PCHCTRL_Register := (GEN => GCLK.GEN_GCLK1, CHEN => True, others => <>);
  GCLK.PCHCTRL (24) := GCLK.PCHCTRL_Element (Value);
  ```

- **Evidence:** GCC arm-eabi with -O2 makes 26 instructions: it builds the record on the stack, field by field, with a
  load and a store for each one. With the constant it makes 4. The reason is that the type of the element has
  `Volatile_Full_Access`, so the aggregate itself is volatile. For a register that is not in an array the record type
  is not volatile, and GCC makes 4 instructions. GNAT-LLVM makes 5 instructions for both (and 12 with the constant).
- **How bad:** medium. The result is right, with one write to the register, but it is slow and large, and the longer
  way is worse with the other compiler.
- **Proposal:** mention it in the documentation of the packages, and report it to GCC. svdgen can't put the aspect on
  the component: Ada has `Atomic_Components` and `Volatile_Components`, but nothing for `Volatile_Full_Access`.

### Awkward: SAMD51: the interrupts of a SERCOM don't say what they are for

- **Wanted:** attach a handler to "DRE" and one to "RXC".
- **Written:** `U.N0_Interrupt` and `U.N2_Interrupt`, after a look at table 10-1 and chapter 34.8.8 of the data sheet.
- **Evidence:** the names are `N0`, `N1`, `N2` and `OTHER`, and the comments are only the names again, as `SERCOM0_0`.
  Line 0 is for bit 0 of INTFLAG (DRE or MB), line 1 for bit 1 (TXC or SB), line 2 for bit 2 (RXC) and the last one
  for the others.
- **How bad:** medium. With the wrong line the handler never runs.
- **Proposal:** the patch gives these interrupts a description, as "INTFLAG bit 0: DRE of USART and SPI, MB of the I2C
  host, PREC of the I2C client". The names should stay: they fit all modes.

### Awkward: both: the same register has other types on the other chip

- **Wanted:** one driver for the SERCOM of both series. All offsets are the same, and nearly all fields.
- **Written:** small packages with one body for each chip, `SERCOM_Data`, `SERCOM_Values` and `Port_Registers`.
- **Evidence:**

  | | SAMD51 | SAMD21 |
  |---|---|---|
  | `USART_INT_DATA` | `Bits_32` | record with `DATA : Bits_9` |
  | `SPIM_DATA` | `Bits_32` | record with `DATA : Bits_9` |
  | `I2CM_DATA` | `Bits_32` | `Bits_8` |
  | `SPIM_CTRLA.DOPO` | number with constants `DOPO_PAD0` | enumeration with `PAD0` |
  | `I2CM_STATUS.BUSSTATE` | enumeration with `IDLE` | `Bits_2` without names |
  | registers of PORT | in the package `PORT` | in the instances `PORT.PORT` and `PORT.PORT_IOBUS` |

- **How bad:** medium for a library for both series, nothing for a program for one chip.
- **Proposal:** a patch gives `BUSSTATE` of the SAMD21 the four values, which its data sheet has as well (chapter 28).
  A patch makes `DATA` of the SAMD51 a record with the field `DATA`, or the other way round. For DOPO: svdgen makes an
  enumeration if all values have a name, else a number with constants. So a patch for one chip changes the kind of the
  type. One option would be to write the constants (`DOPO_PAD0`) for an enumeration, too.

### Awkward: both: names of TXPO and DOPO lead to the wrong pad

- **Wanted:** choose the pad for TxD or for data out by its name.
- **Written:** own names, `SERCOM_Values.Data_3_Clock_1` for `DOPO_PAD2`.
- **Evidence:** the comments in the package itself: `TXPO_PAD2` is "PAD[0] = TxD; PAD[2] = RTS; PAD[3] = CTS", and
  `TXPO_PAD3` is "PAD[0] = TxD", too. `DOPO_PAD2` is "DO on PAD[3], SCK on PAD[1]". The number is the value of the
  field, not the pad. The data sheets have no names, only these descriptions (chapters 34.8.1 and 35.8.1).
- **How bad:** medium. `DIPO`, next to it, has the names `PAD0` to `PAD3`, and there they are the pads.
- **Proposal:** patch: `DO0_SCK1`, `DO3_SCK1` for DOPO, and `TXD0_XCK1`, `TXD0_RTS2_CTS3`, `TXD0_XCK1_TE2` for TXPO.

### Awkward: both: 32 Booleans instead of an array

- **Wanted:** `SWTRIGCTRL.SWTRIG (N) := True`.
- **Written:** `SWTRIGCTRL := To_Register (Shift_Left (1, N))` with an `Unchecked_Conversion` from `Bits_32`.
- **Evidence:** `SWTRIGCTRL_Register` has the components `SWTRIG0` to `SWTRIG31`. The same in `INTSTATUS`, `BUSYCH`
  and `PENDCH`, and 12 of them in `SYNCBUSY` of GCLK, `GENCTRL0` to `GENCTRL11`.
- **How bad:** low.
- **Proposal:** a field with `<dim>` of one bit becomes a packed array of Boolean, or stays a number if a patch says
  so, as `GROUP0_DIRSET` is one: that was good to use.

### Awkward: both: a register in a protected object is a data race for GNATprove

- **Wanted:** a protected object that alone uses the registers of its SERCOM, without a message of GNATprove.
- **Written:** this, and a list of messages that we accept (`known` in `family.toml`). On the SAMD51 there is one
  handler with two pragmas, `pragma Attach_Handler (Handle, Interrupt_ID (U.N0_Interrupt));` and the same for
  `U.N2_Interrupt`.
- **Evidence:** with the main program in the proof:
  `high: possible data race when accessing variable "samd_pac.sercom.sercom3.usart_int_intenset"`. The registers are
  `Volatile_Full_Access`, which is not atomic for SPARK, and a register can't be `Part_Of` a protected object in
  another package. With two handlers, there was one more message, for `USART_INT_DATA`. One handler avoids that one,
  and the SAMD21 uses the same body with one interrupt.
- **How bad:** medium. The list of accepted messages also hides a real race. `hal.py` has a small check of its own for
  the worst case, `only_protected`.
- **Proposal:** none for the packages. The README of svdgen should say which messages to expect, and show the one
  handler.

### Awkward: smaller ones

- **Both, wait loops:** a loop that only reads a flag until it changes gets `warning: statement has no effect`, and a
  procedure with such a loop, `subprogram "Flush" has no effect`. `Async_Writers` says that the chip changes the
  register, but not that it matters to wait. About 20 such warnings for these drivers. They are only warnings. How
  bad: low. Proposal: a note in the documentation: return a status from the loop, then only a few are left.
- **Both, reading an array element:** SPARK wants a local copy of a register, and for an array element the copy needs
  the plain type: `Now : constant GCLK.PCHCTRL_Register := GCLK.PCHCTRL_Register (GCLK.PCHCTRL (Channel));`. With
  `PCHCTRL_Element` GNATprove says:
  `effectively volatile object not at library level is not allowed in SPARK [E0001]`. How bad: low. Proposal: a
  comment in the package at the type `_Element`.
- **Both, long or doubled names:** `SAMPR_SAMPR_16X_FRACTIONAL`, `CHSIZE_CHSIZE_8_BIT`, `AMODE_AMODE_2_ADDRESSES`. How
  bad: low. Proposal: svdgen leaves out the prefix if the name of the value already begins with the name of the field.
- **SAMD51, PORT:** `EVACT0` is an enumeration, and `EVACT1` to `EVACT3` with the same values are `Bits_2`. How bad:
  low. Proposal: patch with `derivedFrom`.
- **Both, `CTRLB.CMD` of the I2C host:** `Bits_2` without names, but the data sheet has a table for it (table 36-4).
  How bad: low. Proposal: patch: `NO_ACTION`, `REPEATED_START`, `READ`, `STOP`.
- **Both, the runtime, not the package:** GNATprove says `this interrupt might be reserved` for each handler, because
  `Ada.Interrupts` of the runtime does not say which ones are reserved. `family.toml` lists this message as known. How
  bad: low, but each program with a handler gets it.

## Good

- **The views of a SERCOM:** the five modes have the same addresses, and the package has one register for each mode,
  as `USART_INT_CTRLA`, `I2CM_CTRLA` and `SPIM_CTRLA`, without a union. A driver uses only the names of its mode, and
  SPARK has no problem with it. `USART_INT_BAUD_FRAC_MODE` as another view of `USART_INT_BAUD` is right, too.
- **`with package U is new SAMD_PAC.SERCOM.Instance (<>)`:** works with both compilers and GNATprove. The record types
  are in `SERCOM`, not in the instance, so all instances share them. The numbers of the interrupts are in the
  instance, so a handler can't be for the wrong SERCOM.
- **Machine code:** as written by hand, but for the case above. SERCOM3, `-O2`, without the return:

  | | GNAT-LLVM | GCC |
  |---|---|---|
  | `USART_INT_CTRLB := (TXEN \| RXEN => True, others => <>)` | address (2), `mov.w`, `str` | `ldr` of the address, `mov.w`, `str` |
  | `USART_INT_CTRLA.ENABLE := True` | address (2), `ldr`, `orr`, `str` | `ldr` of the address, `ldr`, `orr`, `str` |
  | copy, two fields, write back | one `ldr`, one `orr`, one `str` | one `ldr`, `orn` and `bfi`, one `str` |
  | `PCHCTRL (24).CHEN := False` | address (2), `ldr`, `bic`, `str` | `ldr` of the address, `ldr`, `bic`, `str` |

- **Size of an access:** the models in `renode/` refuse an access that has not the full size of its register, and
  there was none, with both compilers.
- **`others => <>`:** the defaults are the reset values, so a driver names only what it changes.
- **Array elements as parameters:** `procedure Select_Function (Pair : in out GROUP0_PMUX_Element; ...)` works, also
  in SPARK, because both groups of PORT have the same type.
- **The flags to wait for:** the records `SYNCBUSY` have each bit by name, and `SYSOP` for I2C only in the view of
  I2C.
- **Right where the data sheet is not:** the head of chapter 22.8.16 gives the offset of `CHCTRLA` as 0x40 + n*0x04.
  The package has 0x40 + n*0x10, as the register summary in front of it.

## What was checked

- Seven programs for the SAMD51 and six for the SAMD21 (`family.toml`) ran in Renode 1.17.1, compiled with GNAT-LLVM
  and with GCC. Renode has a model for the UART of a SERCOM only. The models in `renode/` are ours, from the same data
  sheets: they check that the clocks are on, that pins are connected, that nothing is written too early or while it is
  protected, and the timing of SCL. They can't find a wrong understanding of the data sheet.
- GNATprove proves the drivers and the programs. Exceptions: the messages above, and the parts outside of SPARK that
  need an address or that the DMA controller writes to: `DMA.Copy`, `DMA.Set_Addresses`, `Serial_DMA.Get_Register`,
  and the body of `SAMD_HAL.Memory`.
- Not tested: a real board, the errata, other speeds of SPI and I2C than those in the demos (100 and 400 kHz, 1 and 8
  MHz), arbitration with a second controller other than in the model, and the DMA controller with two channels at
  once.
