--  SPDX-License-Identifier: Apache-2.0
--
--  The signature of a device with registers of 8 bits behind some bus.
--  HAL.I2C_Registers and HAL.SPI_Registers make it from a controller.

pragma
  Warnings (Off, "*is not referenced", Reason => "only names for others");

generic
   with procedure Read
     (First  : Storage_Element;
      Data   : out Storage_Array;
      Status : out Bus_Status);
   --  Reads registers in a row, beginning with First: 1 to 32

   with procedure Write
     (Register : Storage_Element;
      Value    : Storage_Element;
      Status   : out Bus_Status);
package HAL.Register_Bus
  with SPARK_Mode, Pure
is
end HAL.Register_Bus;
