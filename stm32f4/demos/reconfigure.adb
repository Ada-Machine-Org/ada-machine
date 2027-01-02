--  SPDX-License-Identifier: Apache-2.0
--
--  Configure while bytes wait in the queue: they are lost, but Write goes on
--  afterwards. The queue has 8 bytes, and 2 more are in the USART. So with one
--  of these lengths it is full at the moment of the change.

with HAL;
with HAL.Text;
with Serial_Events_Port;
with STM32_HAL.Pin;
with STM32_HAL.Port_A;

procedure Reconfigure
  with SPARK_Mode
is
   use type HAL.Storage_Offset;

   package TX is new STM32_HAL.Pin (STM32_HAL.Port_A.Port, 2);
   package Port renames Serial_Events_Port.Port;
   package Output is new HAL.Text (Port.Write);

   Data : constant HAL.Storage_Array (1 .. 12) := [others => 16#2E#];
begin
   TX.Configure_Function (7);
   Port.Configure (Clock => 42_000_000, Baud => 115_200);
   for Length in HAL.Storage_Offset range 8 .. Data'Last loop
      Port.Write (Data (1 .. Length));
      Port.Configure (Clock => 42_000_000, Baud => 115_200);
      Output.Put_Line ("");
      Output.Put_Line ("after" & Length'Image & " bytes");
   end loop;
   Output.Put_Line ("DONE");
end Reconfigure;
