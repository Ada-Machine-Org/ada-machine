--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
package body Pulse_Train
  with SPARK_Mode,
       Refined_State => (Orders   => (Wanted, Running),
                         Progress => (Current, In_Gap, Active, Used))
is
   --  Volatile, so that what the main program orders is in memory when the
   --  interrupt comes.
   Wanted  : Widths := (others => 0)
     with Volatile, Async_Readers, Async_Writers;
   Running : Boolean := False
     with Volatile, Async_Readers, Async_Writers;

   --  Step's own:
   Current : Widths := (others => 0);
   In_Gap  : Boolean := True;          --  no pulse is being output
   Active  : Channel := Channel'First;
   Used    : Ticks := 0;               --  of the frame, by its pulses so far

   procedure Set (W : Widths) is
   begin
      Wanted := W;
      Running := True;
   end Set;

   procedure Stop is
   begin
      Running := False;
   end Stop;

   procedure Step (Wait : out Ticks) is
      Go : constant Boolean := Running;
   begin
      if not In_Gap then
         Drive (Active, High => False);
         if Active = Channel'Last then
            In_Gap := True;
            Wait := Frame - Used;
            return;
         end if;
         Active := Active + 1;
      elsif Go then
         Current := Wanted;
         In_Gap := False;
         Active := Channel'First;
         Used := 0;
      else
         Wait := Frame;
         return;
      end if;
      Drive (Active, High => True);
      Wait := Current (Active);
      Used := Used + Wait;
   end Step;
end Pulse_Train;
