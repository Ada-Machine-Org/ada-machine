--  SPDX-License-Identifier: Apache-2.0
--
--  Small drivers for the RP2040 and the RP2350, to test the register packages
--  of rp_pac. They are no product: see README.md.
--
--  The registers of both chips are in packages with the same names, so most
--  drivers have one source. What is different is in src/rp2040 and
--  src/rp2350.
--
--  Chapters in the comments are those of the RP2040 datasheet.

package RP_HAL
  with SPARK_Mode, Pure
is
   subtype Unit_Number is Natural range 0 .. 1;
   --  Both chips have two UARTs, two I2C and two SPI controllers

   Max_Clock : constant := 400_000_000;
   --  More than both chips can do, and low enough for sums in 32 bits

   Max_Polls : constant := 1_000_000;
   --  How often a driver looks at a flag that does not change, before it says
   --  Timeout. One look takes at least 8 cycles, so this is 40 ms or more at
   --  200 MHz. One byte takes 0.9 ms on an I2C bus with 10 kHz.

end RP_HAL;
