--  SPDX-License-Identifier: Apache-2.0
--
--  The UART without interrupts: reads a word of five letters, and sends it back

with Board;
with HAL;

procedure Serial
  with SPARK_Mode
is
   Word  : HAL.Storage_Array (1 .. 5) := [others => Character'Pos ('?')];
   Found : Boolean;
   Bad   : Boolean;
   Lost  : Boolean := False;
begin
   Board.Console.Configure (Board.Clock, Board.Baud);
   for Element of Word loop
      for Poll in 1 .. 30_000 loop
         Board.Console.Read (Element, Found, Bad);
         Lost := Lost or Bad;
         exit when Found;
      end loop;
   end loop;
   Board.Output.Put ("read: ");
   Board.Console.Write (Word);
   Board.Output.Put_Line ("");
   Board.Output.Put_Line (if Lost then "FAILED" else "DONE");
   Board.Console.Flush;
end Serial;
