--  SPDX-License-Identifier: Apache-2.0
--
--  USART2 at PA2 and PA3, as on the Nucleo boards: writes a line, then sends
--  back a line that it receives, without waiting for a byte.

with HAL;
with HAL.Text;
with STM32_HAL.Pin;
with STM32_HAL.Port_A;
with STM32_HAL.Serial;
with STM32_PAC.USART;

procedure Serial
  with SPARK_Mode
is
   use type HAL.Storage_Element;

   package TX is new STM32_HAL.Pin (STM32_HAL.Port_A.Port, 2);
   package RX is new STM32_HAL.Pin (STM32_HAL.Port_A.Port, 3);
   package Port is new STM32_HAL.Serial (STM32_PAC.USART.USART2);
   package Output is new HAL.Text (Port.Write);

   APB1 : constant := 42_000_000;
   --  The runtime sets it to a quarter of the 168 MHz of the processor

   Item    : HAL.Storage_Element;
   Success : Boolean;
begin
   TX.Configure_Function (7);
   RX.Configure_Function (7, Pull_Up => True);
   Port.Configure (Clock => APB1, Baud => 115_200);
   Output.Put_Line ("serial: ready");
   Output.Put ("received: ");
   loop
      Port.Read (Item, Success);
      if Success then
         exit when Item = 10;
         Port.Write (Item);
      end if;
   end loop;
   Output.Put_Line ("");
   Port.Flush;
   Output.Put_Line ("DONE");
end Serial;
