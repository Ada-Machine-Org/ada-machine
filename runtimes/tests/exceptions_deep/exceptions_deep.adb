with Checks;
with Climbers;
with Climbing;

procedure Exceptions_Deep is
   Good       : Boolean := True;
   Slow, Fast : Boolean;
   Count      : Natural := 0;
   Inside     : Natural;
begin
   Climbers.Wait_Until_Ready (Slow, Fast, Inside);
   Checks.Check (Slow, "the task that is interrupted");
   Checks.Check (Fast, "the task that interrupts");
   Checks.Check (Inside > 20, "exceptions while another is on its way");

   for Level in 0 .. 9 loop
      Good := Climbing.Survived (Level, 100 + Level, Count) and then Good;
   end loop;

   Checks.Check (Good and then Count = 10, "the main program");
   Checks.Finish;
end Exceptions_Deep;
