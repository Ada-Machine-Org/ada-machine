--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  SPI class vocabulary. Chip select is NOT part of the class: it is a
--  Machine.GPIO.Generic_Digital_Out wired by whoever owns the bus topology
--  (optionally via the Generic_Chip_Select polarity wrapper, a child below).
package Machine.SPI
  with Pure, SPARK_Mode
is
   type Bus_Status is (Ok, Mode_Fault, Other_Error);   --  L2: never waits
   --  Busy: a bus claim (§8.5) was refused because another driver holds
   --  the bus. Not in Bus_Status: L2 cannot observe contention.
   type Transaction_Status is
     (Ok, Timed_Out, Busy, Mode_Fault, Other_Error);

   --  Chip-select polarity. Binary by construction (D8), same discipline as
   --  Machine.GPIO.Level: no tri-state/open-drain CS.
   type CS_Polarity is (Active_Low, Active_High);

   --  Common configuration (§8.5): the settings that differ between
   --  devices on one SPI bus, and nothing else (D8). Mode is the usual
   --  CPOL/CPHA numbering: 0 = (0, 0), 1 = (0, 1), 2 = (1, 0), 3 = (1, 1).
   --  Clock_Hz is an upper bound: an L2 picks the fastest divider that
   --  does not exceed it.
   --
   --  Format is wire framing on the same full-duplex data phase (§8.6):
   --  Motorola SPI or TI synchronous serial (a one-clock frame pulse per
   --  word). Mode applies to Motorola only; the PL022 ignores SPO/SPH in
   --  TI format. Microwire is NOT a value here: it is half-duplex with a
   --  control phase, a different data phase (README §8.6, §19 Q13).
   type Mode_Number is range 0 .. 3;
   type Bit_Order is (MSB_First, LSB_First);
   type Frame_Format is (Motorola, TI_SSP);
   type Hertz is range 1 .. 2 ** 31 - 1;
   type Config is record
      Mode     : Mode_Number  := 0;
      Clock_Hz : Hertz        := 1_000_000;
      Order    : Bit_Order    := MSB_First;
      Format   : Frame_Format := Motorola;
   end record;
end Machine.SPI;
