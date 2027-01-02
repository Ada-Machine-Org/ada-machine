--  SPDX-License-Identifier: Apache-2.0
--
--  A new baud rate while bytes wait in the buffer: they are lost, but Write goes
--  on afterwards. The buffer has 8 bytes, and 2 more are in the USART. So with
--  one of these lengths it is full at the moment of the change.

with Board;
with HAL;
with Interrupt_Board;

procedure Reconfigure
  with SPARK_Mode
is
   use type HAL.Storage_Offset;
   package Port renames Interrupt_Board.Port;
   package Output renames Interrupt_Board.Output;

   Data : constant HAL.Storage_Array (1 .. 12) := [others => 16#55#];
begin
   Interrupt_Board.Console.Configure (Board.Clock, Board.Baud);
   Port.Configure (Board.Clock, 1_200);
   for Length in HAL.Storage_Offset range 8 .. Data'Last loop
      Port.Write (Data (1 .. Length));
      Port.Configure (Board.Clock, 1_200);
      Output.Put_Line ("after" & Length'Image & " bytes");
   end loop;
   Port.Write (Data);
   Output.Put_Line ("DONE");
   loop
      null;
   end loop;
end Reconfigure;
