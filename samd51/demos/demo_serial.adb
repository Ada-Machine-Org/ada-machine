--  SPDX-License-Identifier: Apache-2.0
--
--  A UART: writes a line, then sends back a line that it receives

with Board;
with HAL;

procedure Demo_Serial
  with SPARK_Mode
is
   use type HAL.Storage_Element;

   Line_Feed : constant := 10;

   Item      : HAL.Storage_Element;
   Available : Boolean;
begin
   Board.Start_Console;
   Board.Output.Put_Line ("serial: ready");
   Board.Output.Put ("received: ");
   loop
      Board.Console.Read (Item, Available);
      if Available then
         exit when Item = Line_Feed;
         Board.Console.Write (Item);
      end if;
   end loop;
   Board.Output.Put_Line ("");
   Board.Output.Put_Line ("DONE");
   Board.Console.Flush;
end Demo_Serial;
