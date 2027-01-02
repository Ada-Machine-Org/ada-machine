--  SPDX-License-Identifier: Apache-2.0
--
--  Configure while bytes wait in the queue: they are lost, but Write goes on
--  afterwards. The queue has 100 bytes, and up to 33 are in the UART. So with
--  one of these lengths it is full at the moment of the change.

with Ada.Text_IO;
with HAL; use HAL;
with HAL.Text;
with Interrupt_Board;

procedure Demo_Reconfigure
  with SPARK_Mode
is
   use type Storage_Offset;

   package Output is new HAL.Text (Interrupt_Board.Console.Write);

   Data : constant Storage_Array (1 .. 136) := [others => 16#2E#];
begin
   Interrupt_Board.Start_Console;
   for Length in Storage_Offset range 130 .. Data'Last loop
      Interrupt_Board.Console.Write (Data (1 .. Length));
      Interrupt_Board.Start_Console;
      Output.Put_Line ("");
      Output.Put_Line ("after" & Length'Image & " bytes");
   end loop;
   Output.Put_Line ("all lengths");
   Ada.Text_IO.Put_Line ("DONE");
end Demo_Reconfigure;
