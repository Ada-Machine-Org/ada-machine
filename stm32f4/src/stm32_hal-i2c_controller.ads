--  SPDX-License-Identifier: Apache-2.0
--
--  The controller of an I2C bus, without interrupts:
--
--     package Controller is
--       new STM32_HAL.I2C_Controller (STM32_PAC.I2C.I2C1);
--
--  Write, Read and Write_Read have the profiles that HAL.I2C_Bus needs. Each
--  ends with a STOP, also after an error. Each loop has a limit.
--
--  The errata sheet ES0182 says that the flag for a bus error can come without
--  a reason while the chip is the controller, and that this does not disturb
--  the transfer. So the flag alone is no error here: Bus_Error means that the
--  flag came, and then the transfer did not go on. (From memory: the sheet
--  could not be opened when this was written.)
--
--  Registers and sequences: RM0090, chapter 27.3.3 "I2C master mode", figures
--  "Transfer sequence diagram for master transmitter" and "... receiver". The
--  manual wants the bits ACK and STOP to change at exact places near the end
--  of a reception, and this is why Read has three cases.

with HAL;
with STM32_PAC.I2C;

generic
   with package I is new STM32_PAC.I2C.Instance (<>);
   Polls : Positive := Default_Polls;
package STM32_HAL.I2C_Controller
  with SPARK_Mode
is
   use type HAL.Hertz;
   use type HAL.Bus_Status;

   subtype Possible_Clock is HAL.Hertz range 2_000_000 .. 50_000_000;
   --  Of the bus APB1. Fast mode needs 4 MHz

   subtype Possible_Speed is HAL.Hertz range 10_000 .. 400_000;
   --  Above 100 kHz: fast mode

   procedure Configure (Clock : Possible_Clock; Speed : Possible_Speed)
   with Pre => Speed <= 100_000 or else Clock >= 4_000_000;
   --  Also switches on the clock of the peripheral. The bus is never faster
   --  than Speed. The pins need STM32_HAL.Pin, with Open_Drain. Call it again
   --  after the status Timeout: it resets the peripheral.
   --
   --  The errata sheet ES0182 says that the setup time of a repeated START is
   --  too short for some devices between 88 and 100 kHz. Take 88 kHz or fast
   --  mode

   procedure Write
     (Address : HAL.I2C_Address;
      Data    : HAL.Storage_Array;
      Status  : out HAL.Bus_Status)
   with Pre => Data'Length in HAL.Transfer_Length, Always_Terminates;

   procedure Read
     (Address : HAL.I2C_Address;
      Data    : out HAL.Storage_Array;
      Status  : out HAL.Bus_Status)
   with Pre => Data'Length in HAL.Transfer_Length, Always_Terminates;
   --  For one byte, STOP must be set before it has arrived: 20 us at 400 kHz.
   --  A handler that takes longer at this moment can disturb the transfer.
   --  Two and more bytes do not have this limit

   procedure Write_Read
     (Address  : HAL.I2C_Address;
      Data_Out : HAL.Storage_Array;
      Data_In  : out HAL.Storage_Array;
      Status   : out HAL.Bus_Status)
   with
     Pre =>
       Data_Out'Length in HAL.Transfer_Length
       and then Data_In'Length in HAL.Transfer_Length,
     Always_Terminates;

end STM32_HAL.I2C_Controller;
