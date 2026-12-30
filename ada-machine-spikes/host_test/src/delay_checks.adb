--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with Ada.Text_IO; use Ada.Text_IO;
with Machine.Generic_Clock, Machine.Blocking.Delays;
with Stepping_Clock;

package body Delay_Checks
  with SPARK_Mode => Off     --  drives the non-SPARK Stepping_Clock double
is
   package Clock is new Machine.Generic_Clock
     (Ticks            => Stepping_Clock.Ticks,
      Ticks_Per_Second => Stepping_Clock.Ticks_Per_Second,
      Now              => Stepping_Clock.Now);

   package Delays is new Machine.Blocking.Delays (Clock => Clock);

   procedure Run (All_Ok : out Boolean) is
      Shortest : Natural;
      Longest  : Natural;

      --  One delay at each of the ten phases inside a tick; Want and the
      --  results in tenths of a tick (0.1 ms).
      procedure Sweep (Name : String; Us : Machine.Microseconds;
                       Want, Limit : Natural) is
      begin
         Shortest := Natural'Last;
         Longest  := 0;
         for Phase in 0 .. 9 loop
            Stepping_Clock.Start_At (Phase);
            Delays.Delay_Us (Us);
            Shortest := Natural'Min (Shortest, Stepping_Clock.Elapsed);
            Longest  := Natural'Max (Longest, Stepping_Clock.Elapsed);
         end loop;
         declare
            Ok : constant Boolean := Shortest >= Want and then Longest <= Limit;
         begin
            Put_Line ((if Ok then "PASS  " else "FAIL  ") & Name
                      & ": shortest" & Shortest'Image & ", longest"
                      & Longest'Image & " (0.1 ms), want >=" & Want'Image
                      & " and <=" & Limit'Image);
            All_Ok := All_Ok and then Ok;
         end;
      end Sweep;
   begin
      All_Ok := True;
      --  1 ms on a 1 ms tick: never shorter than 1 ms (">=" returned after
      --  a fraction of a tick when started late in one), and at most the
      --  one partial tick longer -- plus 0.1 ms because each clock read
      --  itself advances this clock by a tenth.
      Sweep ("Delays: Delay_Us (1_000) lasts 1 to 2 ms", 1_000, 10, 21);
      Sweep ("Delays: Delay_Us (0) returns at once", 0, 0, 0);
      --  Whole-time tick computation: 3 s must not cost 3 s + 3000 ticks.
      Stepping_Clock.Start_At (5);
      Delays.Delay_Ms (3_000);
      declare
         E  : constant Natural := Stepping_Clock.Elapsed;
         Ok : constant Boolean := E >= 30_000 and then E <= 30_000 + 40;
      begin
         Put_Line ((if Ok then "PASS  " else "FAIL  ")
                   & "Delays: Delay_Ms (3_000) lasts 3 s plus a few ticks: got"
                   & E'Image & " (0.1 ms)");
         All_Ok := All_Ok and then Ok;
      end;
   end Run;
end Delay_Checks;
