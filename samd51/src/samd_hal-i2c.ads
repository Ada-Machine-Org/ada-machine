--  SPDX-License-Identifier: Apache-2.0
--
--  A SERCOM as I2C controller, without interrupts. SDA is pad 0 and SCL is
--  pad 1, both with a resistor to the supply voltage. The three transfers fit
--  the signature HAL.I2C_Bus.
--
--  Registers: chapter 36 of the data sheet. The driver works with SCLSM = 0
--  and without the smart mode, so each step on the bus is a command of its
--  own.

with HAL;
with SAMD_PAC.SERCOM;

generic
   with package U is new SAMD_PAC.SERCOM.Instance (<>);
package SAMD_HAL.I2C
  with SPARK_Mode
is
   use type HAL.Hertz;
   use type HAL.Storage_Offset;

   subtype Bus_Speed is HAL.Positive_Hertz range 10_000 .. 1_000_000;

   function Is_Possible
     (Clock : HAL.Positive_Hertz; Speed : Bus_Speed) return Boolean
   is (Clock <= 200_000_000
       and then Clock >= 20 * Speed
       and then Clock <= 520 * Speed);
   --  Low and high time of SCL are numbers of 8 bits

   procedure Configure
     (Clock  : HAL.Positive_Hertz;
      Speed  : Bus_Speed;
      Status : out HAL.Bus_Status)
   with
     Pre  => Is_Possible (Clock, Speed),
     Post => Status in HAL.Ok | HAL.Timeout;
   --  Clock: of the channel GCLK_SERCOMn_CORE. The bus is a bit slower than
   --  Speed, because SCL needs time to rise. Call it again after a transfer
   --  that ended with Timeout.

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
   --  With a repeated START between both

end SAMD_HAL.I2C;
