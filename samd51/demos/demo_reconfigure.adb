--  SPDX-License-Identifier: Apache-2.0
--
--  Configure while bytes wait in the queue: they are lost, but Write goes on
--  afterwards. The queue has 16 bytes, and 2 more are in the SERCOM. So with
--  one of these lengths it is full at the moment of the change.

with Ada.Real_Time;
with Board;
with HAL;
with SAMD_HAL.Clocks;
with SAMD_HAL.Pins;
with SAMD_PAC.PORT;
with Serial_Port;

procedure Demo_Reconfigure
  with SPARK_Mode
is
   use Serial_Port;
   use type Ada.Real_Time.Time;
   use type HAL.Bus_Status;
   use type HAL.Storage_Offset;

   Data   : constant HAL.Storage_Array (1 .. 20) := [others => 16#2E#];
   Status : HAL.Bus_Status;
begin
   SAMD_HAL.Clocks.Enable_Source;
   SAMD_HAL.Clocks.Enable_SERCOM (3);
   SAMD_HAL.Pins.Connect (SAMD_HAL.Pins.A, 22, SAMD_PAC.PORT.PMUXE_C);
   SAMD_HAL.Pins.Connect (SAMD_HAL.Pins.A, 23, SAMD_PAC.PORT.PMUXE_C);
   Console.Configure (Board.Clock, Baud => 115_200, Status => Status);
   for Length in HAL.Storage_Offset range 15 .. Data'Last loop
      Console.Write (Data (1 .. Length));
      Console.Configure (Board.Clock, Baud => 115_200, Status => Status);
      Output.Put_Line ("");
      Output.Put_Line
        ((if Status = HAL.Ok then "after" else "FAILED:")
         & Length'Image
         & " bytes");
   end loop;
   Output.Put_Line ("DONE");
   declare
      Now : constant Ada.Real_Time.Time := Ada.Real_Time.Clock;
   begin
      delay until Now + Ada.Real_Time.Milliseconds (10);
   end;
end Demo_Reconfigure;
