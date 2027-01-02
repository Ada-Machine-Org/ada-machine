--  SPDX-License-Identifier: Apache-2.0
--
--  Not in SPARK: it does not allow the attribute Address outside of an address
--  clause, and no machine code.

with System.Machine_Code;

package body STM32_HAL.Memory
  with SPARK_Mode => Off
is

   ---------------------
   -- Prepare_Reading --
   ---------------------

   procedure Prepare_Reading
     (Data    : HAL.Storage_Array;
      Address : out System.Storage_Elements.Integer_Address) is
   begin
      Address := System.Storage_Elements.To_Integer (Data'Address);
      --  "memory": the compiler must not keep a part of Data in a register.
      --  dsb: the processor has written it before it goes on
      System.Machine_Code.Asm
        ("dsb", Clobber => "memory", Volatile => True);
   end Prepare_Reading;

end STM32_HAL.Memory;
