--  SPDX-License-Identifier: Apache-2.0
--
--  Sends with a DMA and waits for its interrupt. The main program counts in
--  the meantime, in a task with a lower priority.

with DMA_Events_Parts; use DMA_Events_Parts;
with HAL;
with HAL.Text;
with STM32_HAL.Pin;
with STM32_HAL.Port_A;
with STM32_HAL.Serial;
with STM32_PAC.USART;

procedure DMA_Events
  with SPARK_Mode
is
   use type HAL.Bus_Status;
   use type HAL.Storage_Offset;

   package TX is new STM32_HAL.Pin (STM32_HAL.Port_A.Port, 2);
   package Port is new STM32_HAL.Serial (STM32_PAC.USART.USART2);
   package Output is new HAL.Text (Port.Write);

   Text         : constant String := "sent with a DMA and an interrupt";
   Line         : HAL.Storage_Array (1 .. Text'Length + 2) := [others => 0];
   Status       : HAL.Bus_Status;
   Before, Now  : Natural;
begin
   TX.Configure_Function (7);
   Port.Configure (Clock => 42_000_000, Baud => 115_200);
   for I in Text'Range loop
      Line (HAL.Storage_Offset (I)) := Character'Pos (Text (I));
   end loop;
   Line (Line'Last - 1 .. Line'Last) := [13, 10];

   Sender.Configure;
   for Round in 1 .. 2 loop
      Before := Work.Rounds;
      Sender.Write (Line, Status);
      Now := Work.Rounds;
      if Status /= HAL.Ok then
         Output.Put_Line ("FAILED: bus error");
      elsif Now = Before then
         Output.Put_Line ("FAILED: the other task did not run");
      end if;
   end loop;
   Output.Put_Line ("DONE");
end DMA_Events;
