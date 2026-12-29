--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  tasking_test -- Machine.Tasking.Bus_Claim with real tasks (TODO.md #13).
--  Prints PASS/FAIL per check and exits 0 only if all passed. Ravenscar:
--  the worker tasks never terminate, so the verdict ends the process.
with Ada.Text_IO;       use Ada.Text_IO;
with Ada.Real_Time;     use Ada.Real_Time;
with GNAT.OS_Lib;
with Machine.SPI;       use Machine.SPI;
with Mock_Tasking_Port; use Mock_Tasking_Port;
with Tasking_Bus;       use Tasking_Bus;
with Workers;

procedure Main is
   All_Ok : Boolean := True;

   procedure Check (Name : String; Got, Want : String; Ok : Boolean) is
   begin
      Put_Line ((if Ok then "PASS  " else "FAIL  ") & "Tasking claim: " & Name
                & ": got " & Got & ", want " & Want);
      All_Ok := All_Ok and then Ok;
   end Check;

   procedure Check_Bool (Name : String; Got, Want : Boolean) is
   begin
      Check (Name, Got'Image, Want'Image, Got = Want);
   end Check_Bool;

   procedure Check_Nat (Name : String; Got, Want : Natural) is
   begin
      Check (Name, Got'Image, Want'Image, Got = Want);
   end Check_Nat;

   procedure Check_Status (Name : String; Got, Want : Transaction_Status) is
   begin
      Check (Name, Got'Image, Want'Image, Got = Want);
   end Check_Status;

   --  Wait (up to Seconds) until Cond holds; False on timeout.
   generic
      with function Cond return Boolean;
   function Wait_For (Seconds : Positive) return Boolean;

   function Wait_For (Seconds : Positive) return Boolean is
      Deadline : constant Time := Clock + Ada.Real_Time.Seconds (Seconds);
   begin
      while not Cond loop
         if Clock > Deadline then
            return False;
         end if;
         delay until Clock + Milliseconds (1);
      end loop;
      return True;
   end Wait_For;

   Target : Natural := 0;
   function All_Finished return Boolean is (Workers.Finished >= Target);
   function Wait_Finished is new Wait_For (All_Finished);

   Status : Transaction_Status;
   T0     : Time;
   Waited : Time_Span;
begin
   --  1. Contention: three tasks, 300 rounds each, one bus. Display's
   --  hand-overs switch the interface while the last frame may still be
   --  shifting out.
   Mock_Tasking_Port.Reset;
   Workers.Clear;
   Target := 3;
   Workers.Start (Workers.Stress, Sensor);
   Workers.Start (Workers.Stress, Display);
   Workers.Start (Workers.Stress, Radio);
   Check_Bool ("stress: all three workers finished", Wait_Finished (60), True);
   Check_Nat ("stress: Acquire failures", Workers.Failures, 0);
   Check_Nat ("stress: two holders at once", Mock_Tasking_Port.Overlaps, 0);
   Check_Nat ("stress: held in the wrong interface", Workers.Mismatches, 0);
   Check_Nat ("stress: Apply under a shifting frame",
              Mock_Tasking_Port.Violations, 0);
   for D in Peer loop
      Check_Nat ("stress: grants to " & D'Image, Workers.Granted (D),
                 Workers.Rounds);
   end loop;
   Check_Bool ("stress: some interface switches",
               Mock_Tasking_Port.Applies > 0, True);
   Check_Bool ("stress: bus free afterwards", Stress.Is_Claimed, False);
   Put_Line ("      (" & Natural'Image (Mock_Tasking_Port.Applies)
             & " interface switches)");

   --  2. Hand-over order: round-robin after the last holder, not FIFO.
   --  Main holds as Radio, Display queues first, then Sensor; the bus
   --  goes to Sensor (next after Radio), then Display.
   declare
      function Display_Pending return Boolean is (Order.Is_Pending (Display));
      function Both_Pending return Boolean is
        (Order.Is_Pending (Display) and then Order.Is_Pending (Sensor));
      function Wait_Display is new Wait_For (Display_Pending);
      function Wait_Both is new Wait_For (Both_Pending);
   begin
      Mock_Tasking_Port.Reset;
      Workers.Clear;
      Status := Ok;
      Order.Acquire (Radio, Cfg_Motorola, Status);
      Check_Status ("order: main holds as RADIO", Status, Ok);
      Workers.Start (Workers.Order, Display);
      Check_Bool ("order: DISPLAY queued", Wait_Display (10), True);
      Workers.Start (Workers.Order, Sensor);
      Check_Bool ("order: SENSOR queued", Wait_Both (10), True);

      Order.Release (Sensor);                    --  not the holder
      Check_Bool ("order: foreign Release ignored", Order.Holds (Radio), True);
      Status := Ok;
      Order.Try_Acquire (Radio, Cfg_Motorola, Status);
      Check_Status ("order: Try_Acquire by the holder (rule 2)", Status, Busy);
      Status := Ok;
      Order.Acquire (Display, Cfg_TI, Status);
      Check_Status ("order: second Acquire by a waiter (rule 2)", Status, Busy);
      Check_Bool ("order: ... its slot kept", Order.Is_Pending (Display), True);

      Target := 2;
      Order.Release (Radio);
      Check_Bool ("order: both waiters served", Wait_Finished (10), True);
      Check ("order: grant order", Workers.Order_Log, "SENSOR,DISPLAY",
             Workers.Order_Log = "SENSOR,DISPLAY");
      Check_Nat ("order: failures", Workers.Failures, 0);
      Check_Bool ("order: bus free afterwards", Order.Is_Claimed, False);

      --  Display as the last holder, Sensor queued before Radio: Radio
      --  first. Neither FIFO nor a fixed priority by Device order would
      --  give that, only round-robin after the holder.
      declare
         function Sensor_Pending return Boolean is (Order.Is_Pending (Sensor));
         function Two_Pending return Boolean is
           (Order.Is_Pending (Sensor) and then Order.Is_Pending (Radio));
         function Wait_Sensor is new Wait_For (Sensor_Pending);
         function Wait_Two is new Wait_For (Two_Pending);
      begin
         Workers.Clear;
         Status := Ok;
         Order.Acquire (Display, Cfg_TI, Status);
         Check_Status ("order: main holds as DISPLAY", Status, Ok);
         Workers.Start (Workers.Order, Sensor);
         Check_Bool ("order: SENSOR queued", Wait_Sensor (10), True);
         Workers.Start (Workers.Order, Radio);
         Check_Bool ("order: RADIO queued", Wait_Two (10), True);
         Target := 2;
         Order.Release (Display);
         Check_Bool ("order: both waiters served", Wait_Finished (10), True);
         Check ("order: grant order", Workers.Order_Log, "RADIO,SENSOR",
                Workers.Order_Log = "RADIO,SENSOR");
      end;
   end;

   --  3. Deadlines (main task alone).
   Mock_Tasking_Port.Reset;
   Status := Ok;
   Short.Acquire (Radio, Cfg_Motorola, Status);
   Check_Status ("timeout: RADIO takes the bus", Status, Ok);
   T0 := Clock;
   Status := Ok;
   Short.Acquire (Sensor, Cfg_Motorola, Status);
   Waited := Clock - T0;
   Check_Status ("timeout: SENSOR waits for a held bus", Status, Timed_Out);
   Check_Bool ("timeout: ... for at least Timeout_Ms",
               Waited >= Milliseconds (30), True);
   Check_Bool ("timeout: ... and its slot withdrawn",
               Short.Is_Pending (Sensor), False);
   Check_Bool ("timeout: RADIO still holds", Short.Holds (Radio), True);
   Status := Ok;
   Short.Try_Acquire (Sensor, Cfg_Motorola, Status);
   Check_Status ("timeout: Try_Acquire on a held bus", Status, Busy);
   Short.Release (Radio);
   Check_Bool ("timeout: bus free after Release", Short.Is_Claimed, False);

   --  The shifter never becomes idle: the switch to TI times out, the bus
   --  is handed back, nothing is reconfigured.
   Mock_Tasking_Port.Hold_Busy (True);
   Status := Ok;
   Short.Acquire (Display, Cfg_TI, Status);
   Check_Status ("idle: switch while busy times out", Status, Timed_Out);
   Check_Bool ("idle: ... bus given back", Short.Is_Claimed, False);
   Check_Nat ("idle: ... no Apply", Mock_Tasking_Port.Applies, 0);
   Status := Ok;
   Short.Try_Acquire (Display, Cfg_TI, Status);
   Check_Status ("idle: Try_Acquire needing a switch while busy", Status, Busy);
   Check_Bool ("idle: ... bus given back", Short.Is_Claimed, False);
   Status := Ok;
   Short.Acquire (Sensor, Cfg_Motorola, Status);
   Check_Status ("idle: same interface needs no idle shifter", Status, Ok);
   Short.Release (Sensor);
   Mock_Tasking_Port.Hold_Busy (False);
   Status := Ok;
   Short.Acquire (Display, Cfg_TI, Status);
   Check_Status ("idle: switch once idle", Status, Ok);
   Check_Nat ("idle: ... one Apply", Mock_Tasking_Port.Applies, 1);
   Check_Bool ("idle: ... port in TI", Mock_Tasking_Port.Active_Format = TI_SSP,
               True);
   Short.Release (Display);
   Check_Nat ("idle: Apply under a shifting frame",
              Mock_Tasking_Port.Violations, 0);

   --  Timeout_Ms = 0: Busy at once, nothing queued.
   Status := Ok;
   Zero.Acquire (Radio, Cfg_Motorola, Status);
   Check_Status ("zero: free bus", Status, Ok);
   Status := Ok;
   Zero.Acquire (Sensor, Cfg_Motorola, Status);
   Check_Status ("zero: Acquire on a held bus", Status, Busy);
   Check_Bool ("zero: ... not queued", Zero.Is_Pending (Sensor), False);
   Zero.Release (Radio);

   --  Chained status (§7.1 rule 1): a pending error skips the claim.
   Status := Mode_Fault;
   Short.Acquire (Sensor, Cfg_Motorola, Status);
   Check_Status ("chained: pending error kept", Status, Mode_Fault);
   Check_Bool ("chained: ... bus untouched", Short.Is_Claimed, False);

   --  4. Ceiling: a task above System.Default_Priority may use an arbiter
   --  with the default ceiling (System.Priority'Last). Calling one whose
   --  ceiling is System.Default_Priority is a ceiling violation; whether
   --  the runtime raises Program_Error for it depends on the runtime (the
   --  native macOS one does not check), so it is reported, not judged.
   --  GNATprove finds such a call statically (see TODO.md #13).
   Workers.Clear;
   Target := 1;
   Workers.Start_Prober;
   Check_Bool ("ceiling: prober finished", Wait_Finished (10), True);
   Check_Bool ("ceiling: default ceiling admits a higher task",
               Workers.Prober_High_Ok, True);
   Put_Line ("INFO  Tasking claim: ceiling: this runtime "
             & (if Workers.Prober_Ceiling_Error then "raises"
                else "does not raise")
             & " Program_Error on a ceiling violation");

   Put_Line ((if All_Ok then "PASS" else "FAIL") & "  tasking_test");
   GNAT.OS_Lib.OS_Exit (if All_Ok then 0 else 1);
end Main;
