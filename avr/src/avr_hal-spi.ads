--  SPDX-License-Identifier: Apache-2.0
--
--  An SPI controller without interrupts, for the AVRs with one SPI:
--
--     package Controller is new AVR_HAL.SPI;
--
--  The SPI does not switch its pins to output: before Configure, the program
--  does so with MOSI, SCK and SS in the port. SS is needed also if it does not
--  select the device: if it is an input and low, the hardware ends the role as
--  controller. Transfer then returns Bus_Error at once, until the next
--  Configure.
--
--  Registers: data sheet of the ATmega328P (DS40002061A), chapter 19

with HAL;

generic
   Polls : Poll_Count := Poll_Count'Last;
   --  The limit for one byte, which takes up to 1024 clock cycles
package AVR_HAL.SPI
  with SPARK_Mode
is
   use type HAL.Hertz;
   use type HAL.Storage_Offset;

   procedure Configure
     (Clock : Clock_Hertz; Speed : HAL.Positive_Hertz; Mode : HAL.SPI_Mode)
   with Pre => (Clock - 1) / Speed < 128, Inline_Always => True;
   --  The fastest clock that is not faster than Speed: between half and a
   --  128th of Clock. The bit with the highest value comes first.

   procedure Transfer
     (Data_Out : HAL.Storage_Array;
      Data_In  : out HAL.Storage_Array;
      Status   : out HAL.Bus_Status)
   with
     Pre =>
       Data_Out'Length in HAL.Transfer_Length
       and then Data_In'Length = Data_Out'Length;

end AVR_HAL.SPI;
