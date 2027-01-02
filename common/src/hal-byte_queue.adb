--  SPDX-License-Identifier: Apache-2.0
--
package body HAL.Byte_Queue
  with SPARK_Mode
is

   procedure Put (Q : in out Queue; Item : Storage_Element) is
      Before_End : constant Storage_Count := Q.Capacity - Q.First;
      --  Elements from First to the end of the array, without First
   begin
      if Q.Used <= Before_End then
         Q.Data (Q.First + Q.Used) := Item;
      else
         Q.Data (Q.Used - Before_End) := Item;
      end if;
      Q.Used := Q.Used + 1;
   end Put;

   procedure Get (Q : in out Queue; Item : out Storage_Element) is
   begin
      Item := Q.Data (Q.First);
      Q.First := (if Q.First = Q.Capacity then 1 else Q.First + 1);
      Q.Used := Q.Used - 1;
   end Get;

   procedure Clear (Q : in out Queue) is
   begin
      Q.First := 1;
      Q.Used := 0;
   end Clear;

end HAL.Byte_Queue;
