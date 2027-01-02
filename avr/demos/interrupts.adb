--  SPDX-License-Identifier: Apache-2.0
--
--  The UART with interrupts: a task sends 200 bytes through a buffer of 8, and
--  this task gets them back, because RXD of USART1 is connected to TXD

with Board;
with HAL;
with Interrupt_Board;

procedure Interrupts
  with SPARK_Mode
is
   use type HAL.Storage_Element;
   package Port renames Interrupt_Board.Port;
   package Output renames Interrupt_Board.Output;

   Item  : HAL.Storage_Element;
   Found : Boolean;
   Lost  : Boolean;
   Good  : Natural := 0;
begin
   Interrupt_Board.Console.Configure (Board.Clock, Board.Baud);
   --  The tasks need about 6000 clock cycles for each byte, so this is almost
   --  the limit for sending and receiving at the same time without a break
   Port.Configure (Board.Clock, 19_200);
   Output.Put_Line ("hello from the interrupt of USART0");

   Port.Read (Item, Found);
   if Found then
      Output.Put_Line ("FAILED: a byte that nobody sent");
   end if;
   Interrupt_Board.Ready.Open;
   for Value in HAL.Storage_Element range 0 .. 199 loop
      pragma Loop_Invariant (Good <= Natural (Value));
      Port.Wait_For (Item);
      if Item = Value then
         Good := Good + 1;
      end if;
   end loop;
   Port.Take_Lost (Lost);
   Output.Put_Line ("USART1:" & Good'Image & " bytes came back");
   Output.Put_Line (if Lost then "FAILED" else "DONE");
   loop
      null;
   end loop;
end Interrupts;
