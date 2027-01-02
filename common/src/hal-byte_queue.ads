--  SPDX-License-Identifier: Apache-2.0
--
--  A queue of bytes for the protected object of a driver with an interrupt.
--  It is no protected object itself: each driver puts one or two of them into
--  its own, which has the priority of the interrupt.

package HAL.Byte_Queue
  with SPARK_Mode, Pure
is
   use type Storage_Offset;

   type Queue (Capacity : Storage_Count) is private
   with Default_Initial_Condition => Length (Queue) = 0;

   function Length (Q : Queue) return Storage_Count
   with Post => Length'Result <= Q.Capacity;

   function Is_Empty (Q : Queue) return Boolean
   is (Length (Q) = 0);

   function Is_Full (Q : Queue) return Boolean
   is (Length (Q) = Q.Capacity);

   procedure Put (Q : in out Queue; Item : Storage_Element)
   with
     Pre  => not Is_Full (Q),
     Post => Length (Q) = Length (Q)'Old + 1;

   procedure Get (Q : in out Queue; Item : out Storage_Element)
   with
     Pre  => not Is_Empty (Q),
     Post => Length (Q) = Length (Q)'Old - 1;
   --  The oldest one

   procedure Clear (Q : in out Queue)
   with Post => Is_Empty (Q);

private

   type Queue (Capacity : Storage_Count) is record
      Data  : Storage_Array (1 .. Capacity) := [others => 0];
      First : Storage_Count := 1;
      --  The oldest one
      Used  : Storage_Count := 0;
   end record
   with
     Type_Invariant =>
       Queue.Used <= Queue.Capacity
       and then Queue.First in 1 .. Storage_Count'Max (Queue.Capacity, 1);

   function Length (Q : Queue) return Storage_Count
   is (Q.Used);

end HAL.Byte_Queue;
