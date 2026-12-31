--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Boot loader of the RX-F801. The chip starts here, at 16#7800#, after every
--  reset.
--
--  If there is a program, it is started at once. Only after switching on, and
--  with channel 8 at GND, a tool gets 3 seconds to begin an upload. If there
--  is no program, or half of one, the loader waits for as long as it takes.
with Boot;
with Boot_Board; use Boot_Board;
with Uploads;

procedure Boot_Main
  with SPARK_Mode, No_Return
is
   Why      : Boot.Reset_Causes;
   Runnable : Boolean;
   Jumper   : Boolean := False;
begin
   Get_Reset_Causes (Why);
   Uploads.Look (Runnable);
   if Boot.May_Look_For_Jumper (Why) then
      Look_For_Jumper (Jumper);
   end if;
   if Jumper or else not Runnable then
      Open;
      Uploads.Run (Runnable);
      Close;
   end if;
   Start_Program;
end Boot_Main;
