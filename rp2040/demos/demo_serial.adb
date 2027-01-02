--  SPDX-License-Identifier: Apache-2.0
--
--  UART0 without interrupts: sends a line, and sends back what it receives until
--  the end of a line.

with Ada.Text_IO;
with Board;
with HAL;

procedure Demo_Serial
  with SPARK_Mode
is
   use type HAL.Storage_Element;

   Item      : HAL.Storage_Element;
   Available : Boolean;
begin
   Board.Start_Console;
   Board.Output.Put_Line ("UART0 is ready");
   loop
      Board.Console.Read (Item, Available);
      if Available then
         exit when Item = 10;
         Board.Console.Write (Item);
      end if;
   end loop;
   Board.Output.Put_Line (" came back");
   Board.Console.Flush;
   Ada.Text_IO.Put_Line ("DONE");
end Demo_Serial;
