--  SPDX-License-Identifier: Apache-2.0
--
package body HAL.I2C_Registers
  with SPARK_Mode
is

   procedure Read
     (First  : Storage_Element;
      Data   : out Storage_Array;
      Status : out Bus_Status) is
   begin
      Bus.Write_Read (Address, [1 => First], Data, Status);
   end Read;

   procedure Write
     (Register : Storage_Element;
      Value    : Storage_Element;
      Status   : out Bus_Status) is
   begin
      Bus.Write (Address, [1 => Register, 2 => Value], Status);
   end Write;

end HAL.I2C_Registers;
