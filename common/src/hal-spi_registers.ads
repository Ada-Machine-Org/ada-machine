--  SPDX-License-Identifier: Apache-2.0
--
--  Registers of 8 bits behind SPI, as Bosch sensors have them: the first byte
--  is the number of the register, with bit 7 set for reading. All registers
--  have bit 7 in their number, so nothing is lost.

with HAL.Register_Bus;
with HAL.SPI_Bus;

generic
   with package Bus is new HAL.SPI_Bus (<>);
package HAL.SPI_Registers
  with SPARK_Mode
is
   procedure Read
     (First  : Storage_Element;
      Data   : out Storage_Array;
      Status : out Bus_Status)
   with Pre => Data'Length in 1 .. 32;

   procedure Write
     (Register : Storage_Element;
      Value    : Storage_Element;
      Status   : out Bus_Status);

   package Registers is new HAL.Register_Bus (Read, Write);

end HAL.SPI_Registers;
