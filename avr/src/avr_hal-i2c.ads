--  SPDX-License-Identifier: Apache-2.0
--
--  An I2C controller without interrupts, for the AVRs with one TWI:
--
--     package Controller is new AVR_HAL.I2C;
--
--  The bus needs pull-up resistors. Those in the chip, which the program can
--  switch on in the port, are too weak for 400 kHz.
--
--  Registers: data sheet of the ATmega328P (DS40002061A), chapter 22; the
--  values of TWSR are in tables 21-3 and 21-4

with HAL;

generic
   Polls : Poll_Count := Poll_Count'Last;
   --  The limit for one byte, with the time that the device holds the clock
package AVR_HAL.I2C
  with SPARK_Mode
is
   use type HAL.Hertz;
   use type HAL.Storage_Offset;

   subtype Bus_Speed is HAL.Positive_Hertz range 1_000 .. 400_000;

   procedure Configure (Clock : Clock_Hertz; Speed : Bus_Speed)
   with Pre => Clock / Speed in 16 .. 32_000, Inline_Always => True;
   --  The bus is not faster than Speed. It can be a little slower. Switches
   --  the TWI on, which takes its two pins from the port.

   --  For each of these: if nobody answers within Polls, Status is Timeout,
   --  and the TWI has released the bus. This is also so if another controller
   --  does not release it.

   procedure Write
     (Address : HAL.I2C_Address;
      Data    : HAL.Storage_Array;
      Status  : out HAL.Bus_Status)
   with Pre => Data'Length in HAL.Transfer_Length;

   procedure Read
     (Address : HAL.I2C_Address;
      Data    : out HAL.Storage_Array;
      Status  : out HAL.Bus_Status)
   with Pre => Data'Length in HAL.Transfer_Length;

   procedure Write_Read
     (Address  : HAL.I2C_Address;
      Data_Out : HAL.Storage_Array;
      Data_In  : out HAL.Storage_Array;
      Status   : out HAL.Bus_Status)
   with
     Pre =>
       Data_Out'Length in HAL.Transfer_Length
       and then Data_In'Length in HAL.Transfer_Length;
   --  With a repeated START between the two parts

end AVR_HAL.I2C;
