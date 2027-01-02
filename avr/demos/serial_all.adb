--  SPDX-License-Identifier: Apache-2.0
--
--  The four USARTs of an ATmega2560 with the same driver. RXD of USART 1 to 3
--  is connected to TXD, so each gets its own bytes back.

with AVR_HAL.Serial;
with AVR_PAC.USART;
with Board;
with HAL;

procedure Serial_All is
   use type HAL.Storage_Element;

   generic
      with package U is new AVR_PAC.USART.Instance (<>);
   procedure Check (Name : String);

   procedure Check (Name : String) is
      package Port is new AVR_HAL.Serial (U);
      Item  : HAL.Storage_Element;
      Found : Boolean;
      Bad   : Boolean;
      Good  : Natural := 0;
   begin
      Port.Configure (Board.Clock, 115_200, Double_Speed => True);
      for Value in HAL.Storage_Element loop
         Port.Write (Value);
         for Poll in 1 .. 1_000 loop
            Port.Read (Item, Found, Bad);
            exit when Found;
         end loop;
         if Found and then not Bad and then Item = Value then
            Good := Good + 1;
         end if;
      end loop;
      Board.Output.Put_Line (Name & ":" & Good'Image & " bytes came back");
   end Check;

   procedure Check_1 is new Check (AVR_PAC.USART.USART1);
   procedure Check_2 is new Check (AVR_PAC.USART.USART2);
   procedure Check_3 is new Check (AVR_PAC.USART.USART3);
begin
   Board.Console.Configure (Board.Clock, Board.Baud);
   Check_1 ("USART1");
   Check_2 ("USART2");
   Check_3 ("USART3");
   Board.Output.Put_Line ("DONE");
end Serial_All;
