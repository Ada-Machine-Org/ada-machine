--  SPDX-License-Identifier: GPL-3.0-or-later WITH GCC-exception-3.1
--
--  System.Heap: the heap of the runtime, all memory between __heap_start and
--  __heap_end of the linker script. "new" and Unchecked_Deallocation come here
--  through System.Memory, exceptions through System.Exceptions.Reserve.
--
--  Nothing here raises an exception, and nothing has to be initialized before
--  the first call. The global lock of System.Soft_Links protects the heap, so
--  a call may come from any task and from a protected handler. The time of
--  Allocate grows with the number of blocks; that of Release is constant.

with System.Storage_Elements;

package System.Heap is
   pragma Preelaborate;

   subtype Bytes is System.Storage_Elements.Integer_Address;
   --  A number of bytes. Not Storage_Count, as the request of a program may be
   --  larger than that: it gets Null_Address, not a failed check.

   function Allocate (Size : Bytes) return Address;
   --  Memory for Size bytes with the greatest alignment that types can have.
   --  Null_Address if there is no block of that size. Size 0 gives memory of
   --  its own too.

   procedure Release (Item : Address; Done : out Boolean);
   --  Gives back what Allocate has returned. Not Done, and nothing changed, if
   --  Item is not memory in use.

   function Capacity (Item : Address) return Bytes;
   --  Bytes that the memory at Item has, at least as many as were asked for;
   --  0 if it is not memory in use.

end System.Heap;
