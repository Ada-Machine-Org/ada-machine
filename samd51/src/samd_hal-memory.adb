--  SPDX-License-Identifier: Apache-2.0
--
with System.Machine_Code;
with System.Storage_Elements;

package body SAMD_HAL.Memory
  with SPARK_Mode => Off
--  SPARK has no attribute Address outside of an aspect, and no machine code
is

   procedure Get_Address
     (Data : HAL.Storage_Array; Address : out SAMD_PAC.Bits_32) is
   begin
      Address :=
        SAMD_PAC.Bits_32 (System.Storage_Elements.To_Integer (Data'Address));
   end Get_Address;

   procedure Synchronize is
   begin
      --  "memory": the compiler, too, must have written all variables before,
      --  and read them again after it
      System.Machine_Code.Asm ("dsb", Clobber => "memory", Volatile => True);
   end Synchronize;

end SAMD_HAL.Memory;
