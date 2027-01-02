--  SPDX-License-Identifier: Apache-2.0
--
--  What a driver with DMA needs, and SPARK does not allow: the address of an
--  array, and an instruction that makes the processor finish its accesses to
--  the memory. So the specification is in SPARK, and the body is not.

with HAL;
with SAMD_PAC;

package SAMD_HAL.Memory
  with SPARK_Mode
is

   procedure Get_Address
     (Data : HAL.Storage_Array; Address : out SAMD_PAC.Bits_32)
   with Global => null, Always_Terminates;
   --  Not a function: two equal arrays have different addresses, but SPARK
   --  takes the result of a function to depend only on the values

   procedure Synchronize
   with Global => null, Always_Terminates;
   --  The DMA controller sees all that the program has written before, and the
   --  program sees what the DMA controller has written before

end SAMD_HAL.Memory;
