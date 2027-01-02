--  SPDX-License-Identifier: Apache-2.0
--
--  Not in SPARK: 'Address is only allowed there to place an object, and there is
--  no machine code.

with System.Machine_Code;
with System.Storage_Elements;

package body RP_HAL.DMA_Memory
  with SPARK_Mode => Off
is

   procedure Get_Address
     (Data : Storage_Array; Address : out RP_PAC.Bits_32) is
   begin
      Address :=
        RP_PAC.Bits_32 (System.Storage_Elements.To_Integer (Data'Address));
   end Get_Address;

   procedure Synchronize is
   begin
      --  "memory": the compiler keeps nothing in registers over this
      System.Machine_Code.Asm ("dmb", Clobber => "memory", Volatile => True);
   end Synchronize;

end RP_HAL.DMA_Memory;
