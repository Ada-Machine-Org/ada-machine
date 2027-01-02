--  SPDX-License-Identifier: Apache-2.0
--
--  The UART with its interrupts. The program sleeps while the bytes come, and
--  then finds them in the queue. Needs the profile light_tasking.

with Ada.Real_Time;
with Board;
with HAL;
with SAMD_HAL.Clocks;
with SAMD_HAL.Pins;
with SAMD_PAC.PORT;
with Serial_Port;

procedure Demo_Interrupt
  with SPARK_Mode
is
   use type Ada.Real_Time.Time;
   use Serial_Port;
   use type HAL.Storage_Element;

   Status    : HAL.Bus_Status;
   Item      : HAL.Storage_Element;
   Available : Boolean;
   Received  : Natural := 0;

   procedure Sleep (Milliseconds : Positive);

   procedure Sleep (Milliseconds : Positive) is
      Now : constant Ada.Real_Time.Time := Ada.Real_Time.Clock;
   begin
      delay until Now + Ada.Real_Time.Milliseconds (Milliseconds);
   end Sleep;

begin
   SAMD_HAL.Clocks.Enable_Source;
   SAMD_HAL.Clocks.Enable_SERCOM (3);
   SAMD_HAL.Pins.Connect (SAMD_HAL.Pins.A, 22, SAMD_PAC.PORT.PMUXE_C);
   SAMD_HAL.Pins.Connect (SAMD_HAL.Pins.A, 23, SAMD_PAC.PORT.PMUXE_C);
   Console.Configure (Board.Clock, Baud => 115_200, Status => Status);

   --  Longer than the queue, so Write waits for the interrupts
   Output.Put_Line ("interrupt: this line is longer than the queue");
   Sleep (400);

   Output.Put ("received while asleep: ");
   for Turn in 1 .. 100 loop
      pragma Loop_Invariant (Received < Turn);
      Console.Read (Item, Available);
      exit when not Available or else Item = 10;
      Console.Write ([1 => Item]);
      Received := Received + 1;
   end loop;
   Output.Put_Line ("");
   Output.Put_Line (if Received = 11 then "DONE" else "FAILED");
   Sleep (10);
end Demo_Interrupt;
