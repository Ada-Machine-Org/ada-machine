--  SPDX-License-Identifier: Apache-2.0
--
--  UART0 with its interrupt: a text that is longer than the queue and the FIFO
--  together, and then what it receives, until the end of a line.

with Ada.Text_IO;
with Interrupt_Board;
with HAL; use HAL;
with HAL.Text;

procedure Demo_Interrupt
  with SPARK_Mode
is
   use type Storage_Element;

   package Output is new HAL.Text (Interrupt_Board.Console.Write);

   Item : Storage_Element;
   Lost : Natural;
begin
   Interrupt_Board.Start_Console;
   for Line in Character range '1' .. '6' loop
      Output.Put_Line (Line & " of 6 lines with forty letters, or so");
   end loop;

   loop
      Interrupt_Board.Console.Wait_Read (Item);
      exit when Item = 10;
      Interrupt_Board.Console.Write ([1 => Item]);
   end loop;
   Output.Put_Line (" came back");

   Interrupt_Board.Console.Get_Lost (Lost);
   Output.Put_Line (if Lost = 0 then "nothing lost" else "FAILED: bytes lost");
   Ada.Text_IO.Put_Line ("DONE");
end Demo_Interrupt;
