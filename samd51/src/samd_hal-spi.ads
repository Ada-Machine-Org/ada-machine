--  SPDX-License-Identifier: Apache-2.0
--
--  A SERCOM as SPI controller with 8 bits, the highest bit first, without
--  interrupts. The pin that selects the device belongs to the program.
--  Transfer fits the signature HAL.SPI_Bus.
--
--  Registers: chapter 35 of the data sheet.

with HAL;
with SAMD_PAC.SERCOM;

generic
   with package U is new SAMD_PAC.SERCOM.Instance (<>);
   Output_Pads : SAMD_PAC.SERCOM.DOPO_Field;
   --  Data out and clock: one of the constants in SAMD_HAL.SERCOM_Values
   Input_Pad   : SAMD_PAC.SERCOM.DIPO_Field;
package SAMD_HAL.SPI
  with SPARK_Mode
is
   use type HAL.Hertz;
   use type HAL.Storage_Offset;

   function Is_Possible (Clock, Speed : HAL.Positive_Hertz) return Boolean
   is (Clock <= 200_000_000
       and then Speed <= Clock / 2
       and then Speed > (Clock - 1) / 512);
   --  The divider is 2, 4, 6 .. 512

   procedure Configure
     (Clock, Speed : HAL.Positive_Hertz;
      Mode         : HAL.SPI_Mode;
      Status       : out HAL.Bus_Status)
   with
     Pre  => Is_Possible (Clock, Speed),
     Post => Status in HAL.Ok | HAL.Timeout;
   --  Clock: of the channel GCLK_SERCOMn_CORE. SCK gets the next possible
   --  frequency that is not higher than Speed.

   procedure Transfer
     (Data_Out : HAL.Storage_Array;
      Data_In  : out HAL.Storage_Array;
      Status   : out HAL.Bus_Status)
   with
     Pre  =>
       Data_Out'Length in HAL.Transfer_Length
       and then Data_In'Length = Data_Out'Length,
     Post => Status in HAL.Ok | HAL.Timeout;
   --  Ends when the last bit is on the wire, so the device can be released

end SAMD_HAL.SPI;
