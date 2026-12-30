with Ada.Real_Time; use Ada.Real_Time;
with Ada.Text_IO;
with Alarms;

procedure Event_Ceiling_Test is

   procedure Check (Passed : Boolean; Name : String) is
   begin
      Ada.Text_IO.Put_Line ((if Passed then "ok     " else "FAILED ") & Name);
   end Check;

begin
   for Round in 1 .. 5 loop
      Alarms.Object.Work_Past (Clock + Milliseconds (5));
      delay until Clock + Milliseconds (5);
      if Alarms.Object.Calls /= Round then
         Check (False, "one call for each event");
      end if;
   end loop;

   Check (Alarms.Object.Calls = 5, "every event has come");
   Check (not Alarms.Object.Disturbed, "none during the protected action");
   Ada.Text_IO.Put_Line ("DONE 2 checks");
end Event_Ceiling_Test;
