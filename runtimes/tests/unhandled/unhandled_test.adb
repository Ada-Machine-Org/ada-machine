with Ada.Real_Time; use Ada.Real_Time;
with Ada.Text_IO;
with Unhandled_Task;
pragma Unreferenced (Unhandled_Task);

procedure Unhandled_Test is
begin
   Ada.Text_IO.Put_Line ("main is alive");
   delay until Clock + Milliseconds (200);
   Ada.Text_IO.Put_Line ("main is still alive");
end Unhandled_Test;
