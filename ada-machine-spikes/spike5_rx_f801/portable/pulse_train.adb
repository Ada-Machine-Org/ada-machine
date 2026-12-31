--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
package body Pulse_Train
  with SPARK_Mode,
       Refined_State => (Orders   => (Wanted, Newest, Running),
                         Progress => (Current, In_Gap, Active, Used))
is
   --  Two sets of widths: Step reads the newest, Set writes the other one
   --  and then declares it the newest. Volatile, so that this order holds in
   --  memory; Atomic, so that a flag is either old or new.
   type Pair is array (Boolean) of Widths;
   Wanted  : Pair := (others => (others => 0))
     with Volatile, Async_Readers, Async_Writers;
   Newest  : Boolean := False
     with Atomic, Async_Readers, Async_Writers;
   Running : Boolean := False
     with Atomic, Async_Readers, Async_Writers;

   --  Step's own:
   Current : Widths := (others => 0);
   In_Gap  : Boolean := True;          --  no pulse is being output
   Active  : Channel := Channel'First;
   Used    : Ticks := 0;               --  of the frame, by its pulses so far

   Skip : constant Ticks := Longest / 8;     --  the turn of a skipped channel

   procedure Set (W : Widths) is
      In_Use : constant Boolean := Newest;
   begin
      Wanted (not In_Use) := W;
      Newest := not In_Use;
      Running := True;
   end Set;

   procedure Stop is
   begin
      Running := False;
   end Stop;

   procedure Step (Wait : out Ticks) is
      Go     : constant Boolean := Running;
      Latest : constant Boolean := Newest;
      First  : Width;
   begin
      if not In_Gap then
         Drive (Active, High => False);
         if Active = Channel'Last then
            In_Gap := True;
            Wait := Frame - Used;
            return;
         end if;
         Active := Active + 1;
         Drive (Active, High => Current (Active) > 0);
      elsif Go then
         Active := Channel'First;
         First := Wanted (Latest) (Active);
         Drive (Active, High => First > 0);
         --  Only now: the time for copying would be missing from the pulse.
         Current := Wanted (Latest);
         In_Gap := False;
         Used := 0;
      else
         Wait := Frame;
         return;
      end if;
      Wait := (if Current (Active) > 0 then Current (Active) else Skip);
      Used := Used + Wait;
   end Step;
end Pulse_Train;
