--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with Ada.Real_Time;
with Machine.Tasking.Spans;

package body Machine.Tasking.Bus_Claim
  with SPARK_Mode
is

   use type Ada.Real_Time.Time;

   type Flags is array (Device) of Boolean;

   type Outcome is (Taken, Queued, Refused);

   --  All claim state. Every operation is a few flag updates and at most
   --  one scan over Device: bounded, never blocking, fit for a ceiling
   --  at interrupt level.
   protected Arbiter
     with Priority => Ceiling
   is
      --  Acquire: take a free bus, or queue Dev for the next hand-over.
      --  Refused: Dev already holds or awaits the bus (rule 2).
      procedure Take_Or_Queue (Dev : Device; Result : out Outcome);

      --  Try_Acquire: take a free bus with nobody waiting, or nothing.
      procedure Take_Now (Dev : Device; Got : out Boolean);

      --  A waiter's deadline passed: drop its pending slot. Granted
      --  reports a hand-over that came first; the waiter then keeps it.
      procedure Withdraw (Dev : Device; Granted : out Boolean);

      --  Give the bus up (holder only) and hand it on, round-robin.
      procedure Release (Dev : Device);

      --  The holder switched the peripheral to Cfg.
      procedure Configured (Cfg : Config);

      function Holds (Dev : Device) return Boolean;
      function Pending_For (Dev : Device) return Boolean;
      function Claimed_Now return Boolean;
      function Active return Config;
   private
      Claimed       : Boolean := False;
      Holder        : Device  := Device'First;
      Pending       : Flags   := (others => False);
      Last          : Device  := Device'Last;   --  first grant: Device'First
      Active_Config : Config  := Initial_Config;
   end Arbiter;

   protected body Arbiter is

      procedure Take (Dev : Device) is
      begin
         Claimed := True;
         Holder  := Dev;
         Last    := Dev;
      end Take;

      procedure Take_Or_Queue (Dev : Device; Result : out Outcome) is
      begin
         if Pending (Dev) or else (Claimed and then Holder = Dev) then
            Result := Refused;
         elsif not Claimed then
            --  Nothing can be pending on a free bus: Release hands the bus
            --  straight to a waiter, so the queue is empty when it is free.
            Take (Dev);
            Result := Taken;
         else
            Pending (Dev) := True;
            Result := Queued;
         end if;
      end Take_Or_Queue;

      procedure Take_Now (Dev : Device; Got : out Boolean) is
      begin
         Got := not Claimed;
         if Got then
            Take (Dev);
         end if;
      end Take_Now;

      procedure Withdraw (Dev : Device; Granted : out Boolean) is
      begin
         Pending (Dev) := False;
         Granted := Claimed and then Holder = Dev;
      end Withdraw;

      procedure Release (Dev : Device) is
         D : Device := Last;
      begin
         if not Claimed or else Holder /= Dev then
            return;                           --  not the holder: no effect
         end if;
         Claimed := False;
         --  Round-robin: the first pending device after the last holder.
         for Step in 1 .. Device'Pos (Device'Last) - Device'Pos (Device'First)
                          + 1
         loop
            D := (if D = Device'Last then Device'First else Device'Succ (D));
            if Pending (D) then
               Pending (D) := False;
               Take (D);
               return;
            end if;
         end loop;
      end Release;

      procedure Configured (Cfg : Config) is
      begin
         Active_Config := Cfg;
      end Configured;

      function Holds (Dev : Device) return Boolean is
        (Claimed and then Holder = Dev);
      function Pending_For (Dev : Device) return Boolean is (Pending (Dev));
      function Claimed_Now return Boolean is (Claimed);
      function Active return Config is (Active_Config);

   end Arbiter;

   Poll_Period : constant Ada.Real_Time.Time_Span :=
     Machine.Tasking.Spans.Span_Of_Us (Poll_Period_Us);

   --  Sleep one poll period, but not past Deadline.
   procedure Pause (Now, Deadline : Ada.Real_Time.Time) is
      Next_Wake : constant Ada.Real_Time.Time := Now + Poll_Period;
   begin
      delay until (if Next_Wake < Deadline then Next_Wake else Deadline);
   end Pause;

   --  Only the holder gets here. Switch to Cfg once the shifter is idle;
   --  Wait = False is the Try_Acquire form (not idle = failure at once).
   --  Every volatile read (protected function, Clock, Is_Idle) is taken
   --  alone into a local first (SPARK RM 7.1.3(9)).
   procedure Configure (Cfg      : Config;
                        Wait     : Boolean;
                        Deadline : Ada.Real_Time.Time;
                        Ok       : out Boolean)
   is
      Current  : constant Config := Arbiter.Active;
      Idle_Now : Boolean;
      Now      : Ada.Real_Time.Time;
   begin
      Ok := True;
      if Cfg = Current then
         return;
      end if;
      loop
         Idle_Now := Is_Idle;
         exit when Idle_Now;
         if not Wait then
            Ok := False;
            return;
         end if;
         Now := Ada.Real_Time.Clock;
         if Now >= Deadline then
            Ok := False;
            return;
         end if;
         Pause (Now, Deadline);
      end loop;
      Apply (Cfg);
      Arbiter.Configured (Cfg);
   end Configure;

   procedure Acquire (Dev : Device; Cfg : Config; Status : in out Status_Kind)
   is
      Start    : constant Ada.Real_Time.Time := Ada.Real_Time.Clock;
      Deadline : constant Ada.Real_Time.Time :=
        Start + Machine.Tasking.Spans.Span_Of_Ms (Timeout_Ms);
      Result   : Outcome;
      Got      : Boolean;
      Now      : Ada.Real_Time.Time;
   begin
      if Status /= Ok_Status then
         return;                              --  chained: skip if pending
      end if;
      Arbiter.Take_Or_Queue (Dev, Result);
      case Result is
         when Refused =>
            Status := Busy_Status;
            return;
         when Taken =>
            null;
         when Queued =>
            loop
               Got := Arbiter.Holds (Dev);
               exit when Got;
               Now := Ada.Real_Time.Clock;
               if Timeout_Ms = 0 or else Now >= Deadline then
                  Arbiter.Withdraw (Dev, Got);
                  exit when Got;              --  handed over just in time
                  Status := (if Timeout_Ms = 0 then Busy_Status
                             else Timed_Out_Status);
                  return;
               end if;
               Pause (Now, Deadline);
            end loop;
      end case;
      Configure (Cfg, Timeout_Ms /= 0, Deadline, Got);
      if not Got then                         --  never became idle: hand it
         Arbiter.Release (Dev);               --  on, nothing was changed
         Status := (if Timeout_Ms = 0 then Busy_Status else Timed_Out_Status);
      end if;
   end Acquire;

   procedure Try_Acquire (Dev : Device; Cfg : Config;
                          Status : in out Status_Kind)
   is
      Got : Boolean;
   begin
      if Status /= Ok_Status then
         return;
      end if;
      Arbiter.Take_Now (Dev, Got);
      if not Got then
         Status := Busy_Status;
         return;
      end if;
      Configure (Cfg, False, Ada.Real_Time.Time_First, Got);
      if not Got then
         Arbiter.Release (Dev);
         Status := Busy_Status;
      end if;
   end Try_Acquire;

   procedure Release (Dev : Device) is
   begin
      Arbiter.Release (Dev);
   end Release;

   function Is_Claimed return Boolean is
      Now : constant Boolean := Arbiter.Claimed_Now;
   begin
      return Now;
   end Is_Claimed;

   function Holds (Dev : Device) return Boolean is
      Now : constant Boolean := Arbiter.Holds (Dev);
   begin
      return Now;
   end Holds;

   function Is_Pending (Dev : Device) return Boolean is
      Now : constant Boolean := Arbiter.Pending_For (Dev);
   begin
      return Now;
   end Is_Pending;

   package body Generic_Device_Claim
     with SPARK_Mode
   is
      procedure Acquire (Status : in out Status_Kind) is
      begin
         Bus_Claim.Acquire (Dev, Device_Config, Status);
      end Acquire;

      procedure Try_Acquire (Status : in out Status_Kind) is
      begin
         Bus_Claim.Try_Acquire (Dev, Device_Config, Status);
      end Try_Acquire;

      procedure Release is
      begin
         Bus_Claim.Release (Dev);
      end Release;

      procedure Acquire (Cfg : Config; Status : in out Status_Kind) is
      begin
         Bus_Claim.Acquire (Dev, Cfg, Status);
      end Acquire;

      procedure Try_Acquire (Cfg : Config; Status : in out Status_Kind) is
      begin
         Bus_Claim.Try_Acquire (Dev, Cfg, Status);
      end Try_Acquire;
   end Generic_Device_Claim;

end Machine.Tasking.Bus_Claim;
