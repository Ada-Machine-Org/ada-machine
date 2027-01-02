--  SPDX-License-Identifier: Apache-2.0
--
--  Memory that a DMA reads

with HAL;
with System.Storage_Elements;

package STM32_HAL.Memory
  with SPARK_Mode
is

   procedure Prepare_Reading
     (Data    : HAL.Storage_Array;
      Address : out System.Storage_Elements.Integer_Address)
   with Pre => Data'Length > 0, Global => null, Always_Terminates;
   --  Where Data is, for a DMA that reads it. All that the program has
   --  written to Data is in memory afterwards. Data must not change before
   --  the DMA has finished: call this in a subprogram that gets Data as its
   --  parameter and waits for the end.

end STM32_HAL.Memory;
