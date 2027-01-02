--  SPDX-License-Identifier: Apache-2.0
--
--  An SPI controller without interrupts, for words of 8 bits. Chapter 4.4; the
--  peripheral is a PL022 of Arm.

with HAL;             use HAL;
with RP_HAL.Pins;
with RP_PAC.Interrupts;
with RP_PAC.SPI;

generic
   with package U is new RP_PAC.SPI.Instance (<>);
package RP_HAL.SPI
  with SPARK_Mode
is
   use type Storage_Offset;

   Number : constant Unit_Number :=
     (if U.Interrupt = RP_PAC.Interrupts.SPI0_IRQ then 0 else 1);

   function Is_Possible (Clock, Speed : Positive_Hertz) return Boolean
   is (Clock <= Max_Clock
       and then Speed <= Clock / 2
       and then Clock / Speed < 254 * 256);

   procedure Configure (Clock, Speed : Positive_Hertz; Mode : SPI_Mode)
   with Pre => Is_Possible (Clock, Speed);
   --  Clock is that of clk_peri. The speed of the bus is not above Speed, and
   --  at most 0.4 % below the best one that the two dividers can make. Connect
   --  the pins after this. Also do this again after a Timeout: bytes of the
   --  last transfer can still be in the FIFO

   procedure Connect_Pins (RX, SCK, TX : Pins.Pin_Number)
   with
     Pre =>
       Pins.Is_SPI_RX (RX)
       and then Pins.SPI_Of (RX) = Number
       and then Pins.Is_SPI_SCK (SCK)
       and then Pins.SPI_Of (SCK) = Number
       and then Pins.Is_SPI_TX (TX)
       and then Pins.SPI_Of (TX) = Number;
   --  The pin that selects the device is a normal output: in the modes 0 and 2
   --  the pin of the peripheral goes up after each byte

   procedure Transfer
     (Data_Out : Storage_Array;
      Data_In  : out Storage_Array;
      Status   : out Bus_Status)
   with
     Pre =>
       Data_Out'Length in Transfer_Length
       and then Data_In'Length = Data_Out'Length;

end RP_HAL.SPI;
