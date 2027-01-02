--  SPDX-License-Identifier: Apache-2.0
--
--  Not in SPARK: the text goes to Ada.Text_IO of the PC, and the state is the
--  one of that unit, which has another name there.

with Ada.Text_IO;

package body Model_Output
  with SPARK_Mode => Off
is
   procedure Write (Data : HAL.Storage_Array) is
   begin
      for Element of Data loop
         if Element not in 13 | 10 then
            Ada.Text_IO.Put (Character'Val (Element));
         elsif Element in 10 then
            Ada.Text_IO.New_Line;
         end if;
      end loop;
   end Write;
end Model_Output;
