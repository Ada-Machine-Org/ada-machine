--  SPDX-License-Identifier: Apache-2.0
--
--  The same as the demo serial, but with an interrupt and queues. The text is
--  longer than the queue, and it waits for received bytes.

with HAL;
with HAL.Text;
with Serial_Events_Port;
with STM32_HAL.Pin;
with STM32_HAL.Port_A;

procedure Serial_Events
  with SPARK_Mode
is
   use type HAL.Storage_Element;

   package TX is new STM32_HAL.Pin (STM32_HAL.Port_A.Port, 2);
   package RX is new STM32_HAL.Pin (STM32_HAL.Port_A.Port, 3);
   package Port renames Serial_Events_Port.Port;
   package Output is new HAL.Text (Port.Write);

   Item    : HAL.Storage_Element;
   Success : Boolean;
   Lost    : Natural;
begin
   TX.Configure_Function (7);
   RX.Configure_Function (7, Pull_Up => True);
   Port.Configure (Clock => 42_000_000, Baud => 115_200);
   Output.Put_Line ("serial with an interrupt: ready");
   Port.Read (Item, Success);
   Output.Put_Line (if Success then "FAILED: a byte" else "nothing yet");
   Output.Put ("received: ");
   loop
      Port.Wait_And_Read (Item);
      exit when Item = 10;
      Port.Write ([1 => Item]);
   end loop;
   Port.Take_Lost (Lost);
   Output.Put_Line ("");
   Output.Put_Line (if Lost = 0 then "DONE" else "FAILED: lost bytes");
end Serial_Events;
