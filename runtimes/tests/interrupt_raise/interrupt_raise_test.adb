with Ada.Real_Time;               use Ada.Real_Time;
with Ada.Real_Time.Timing_Events; use Ada.Real_Time.Timing_Events;
with Ada.Text_IO;
with Raisers;

procedure Interrupt_Raise_Test is

   procedure Check (Passed : Boolean; Name : String) is
   begin
      Ada.Text_IO.Put_Line ((if Passed then "ok     " else "FAILED ") & Name);
   end Check;

begin
   Set_Handler (Raisers.Event, Clock + Milliseconds (5),
                Raisers.Object.Handles'Access);
   delay until Clock + Milliseconds (20);
   Check (Raisers.Object.Handled, "raised and handled in an interrupt");

   for Round in 1 .. 5 loop
      Set_Handler (Raisers.Event, Clock + Milliseconds (5),
                   Raisers.Object.Propagates'Access);
      delay until Clock + Milliseconds (20);
   end loop;
   Check (Raisers.Object.Entered, "raised without a handler");
   Check (not Raisers.Object.Went_On, "nothing behind it is executed");
   Ada.Text_IO.Put_Line ("DONE 3 checks");
end Interrupt_Raise_Test;
