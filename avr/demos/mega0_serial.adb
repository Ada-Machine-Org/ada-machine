--  SPDX-License-Identifier: Apache-2.0
--
--  The UART of an ATmega4809: text on USART0 (pin PA0), and USART1 (pin PC0)
--  gets its own bytes back. The clock is the one after a reset: a sixth of
--  20 MHz.

with AVR_HAL.Mega0_Serial;
with AVR_PAC.PORT;
with AVR_PAC.USART;
with HAL.Text;

procedure Mega0_Serial is
   use type HAL.Storage_Element;

   package Console is new AVR_HAL.Mega0_Serial (AVR_PAC.USART.USART0);
   package Output is new HAL.Text (Console.Write);
   package Loop_Back is new AVR_HAL.Mega0_Serial (AVR_PAC.USART.USART1);

   Clock : constant := 20_000_000 / 6;
   Item  : HAL.Storage_Element;
   Found : Boolean;
   Bad   : Boolean;
   Good  : Natural := 0;
begin
   AVR_PAC.PORT.PORTA.DIRSET := 2#1#;
   AVR_PAC.PORT.PORTC.DIRSET := 2#1#;
   Console.Configure (Clock, 38_400);
   Loop_Back.Configure (Clock, 115_200);
   Output.Put_Line ("hello from an ATmega4809");
   for Value in HAL.Storage_Element loop
      Loop_Back.Write (Value);
      for Poll in 1 .. 1_000 loop
         Loop_Back.Read (Item, Found, Bad);
         exit when Found;
      end loop;
      if Found and then not Bad and then Item = Value then
         Good := Good + 1;
      end if;
   end loop;
   Output.Put_Line ("USART1:" & Good'Image & " bytes came back");
   Output.Put_Line ("DONE");
end Mega0_Serial;
