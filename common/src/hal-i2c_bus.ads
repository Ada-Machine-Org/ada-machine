--  SPDX-License-Identifier: Apache-2.0
--
--  The signature of an I2C controller: what a driver of a family has to offer.
--  A driver for a device takes an instance of it:
--
--     package Bus is new HAL.I2C_Bus
--       (Controller.Write, Controller.Read, Controller.Write_Read);
--
--  Each call is a whole transfer, from START to STOP. Each array has a length
--  in Transfer_Length. If Status is not Ok, the received bytes mean nothing.

pragma
  Warnings (Off, "*is not referenced", Reason => "only names for others");

generic
   with procedure Write
     (Address : I2C_Address; Data : Storage_Array; Status : out Bus_Status);

   with procedure Read
     (Address : I2C_Address;
      Data    : out Storage_Array;
      Status  : out Bus_Status);

   with procedure Write_Read
     (Address  : I2C_Address;
      Data_Out : Storage_Array;
      Data_In  : out Storage_Array;
      Status   : out Bus_Status);
   --  Writes, then reads after a repeated START, without a STOP between
package HAL.I2C_Bus
  with SPARK_Mode, Pure
is
end HAL.I2C_Bus;
