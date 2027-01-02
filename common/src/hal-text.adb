--  SPDX-License-Identifier: Apache-2.0
--
package body HAL.Text
  with SPARK_Mode
is

   procedure Put (Item : String) is
   begin
      for C of Item loop
         Write ([1 => Character'Pos (C)]);
      end loop;
   end Put;

   procedure Put_Line (Item : String) is
   begin
      Put (Item);
      Write ([1 => 13, 2 => 10]);
   end Put_Line;

end HAL.Text;
