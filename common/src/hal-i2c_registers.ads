--  SPDX-License-Identifier: Apache-2.0
--
--  Registers of 8 bits behind I2C, as most sensors have them: the first byte
--  that the controller writes is the number of the register, and reading goes
--  on with the next register.

with HAL.I2C_Bus;
with HAL.Register_Bus;

generic
   with package Bus is new HAL.I2C_Bus (<>);
   Address : I2C_Address;
package HAL.I2C_Registers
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

end HAL.I2C_Registers;
