with Ada.Real_Time; use Ada.Real_Time;
with Checks;

procedure Long_Delay is
   Start : constant Time := Clock;
   Good  : Boolean := True;
   Next  : Time := Start;
   Now   : Time;
begin
   --  Twice around the counter in one delay, then in steps of ten minutes

   Next := Start + Seconds (9_000);
   delay until Next;
   Now := Clock;
   Checks.Check (Now >= Next and then Now - Next < Milliseconds (10),
                 "delay of 9000 s");

   for J in 1 .. 10 loop
      Next := Next + Seconds (600);
      delay until Next;
      Now := Clock;
      Good := Good and then Now >= Next
        and then Now - Next < Milliseconds (10);
   end loop;

   Checks.Check (Good, "ten delays of 600 s");

   --  Around the time that programming the alarm takes: one that is missed
   --  comes 72 minutes late

   Good := True;
   for J in 1 .. 3_000 loop
      Next := Clock + Nanoseconds (J mod 60 * 500);
      delay until Next;
      Now := Clock;
      Good := Good and then Now >= Next
        and then Now - Next < Milliseconds (1);
   end loop;

   Checks.Check (Good, "3000 delays of 0 .. 30 us");
   Checks.Finish;
end Long_Delay;
