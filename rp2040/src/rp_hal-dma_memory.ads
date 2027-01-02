--  SPDX-License-Identifier: Apache-2.0
--
--  What a driver with DMA needs and SPARK does not have: the address of an
--  array as a number for a register, and an order between the memory and the
--  registers.

with HAL;    use HAL;
with RP_PAC;

package RP_HAL.DMA_Memory
  with SPARK_Mode
is
   procedure Get_Address
     (Data : Storage_Array; Address : out RP_PAC.Bits_32)
   with Pre => Data'Length > 0, Global => null, Always_Terminates;
   --  Of the first byte. An array without fixed bounds is always passed by
   --  reference, so this is the array of the caller and no copy. Not a
   --  function: two equal arrays have different addresses, but for SPARK the
   --  result of a function depends only on the values

   procedure Synchronize
   with Global => null, Always_Terminates;
   --  All writes to memory before this call are done, and memory is read again
   --  after it. Before a channel starts, and after it has finished

end RP_HAL.DMA_Memory;
