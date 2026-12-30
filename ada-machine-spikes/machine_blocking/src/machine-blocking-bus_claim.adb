--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
package body Machine.Blocking.Bus_Claim
  with SPARK_Mode
is

   use type Clock.Ticks;

   --  Shared with interrupt context (an ISR may Try_Acquire/Release), so
   --  Volatile: the spin in Acquire must re-read it. Async_Readers/
   --  Async_Writers only -- no Effective_Reads/Writes on a plain RAM flag
   --  (see Machine.Async.SPI for why that matters to flow analysis).
   Claimed : Boolean := False with Volatile, Async_Readers, Async_Writers;

   --  Touched only by the claim holder, so not volatile.
   Active_Config : Config := Initial_Config;

   function Ticks_For_Ms (Ms : Milliseconds) return Clock.Ticks is
      TPS : constant Long_Long_Integer :=
        Long_Long_Integer (Clock.Ticks_Per_Second);
      N   : constant Long_Long_Integer :=
        (Long_Long_Integer (Ms) * TPS + 999) / 1_000;
   begin
      return Clock.Ticks'Mod (N);
   end Ticks_For_Ms;

   --  Test-and-set under the critical section. The volatile read is taken
   --  alone into a local (SPARK RM 7.1.3(9)).
   procedure Take (Got : out Boolean) is
      Mask : constant Critical.Mask_State := Critical.Enter;
      Was  : constant Boolean := Claimed;
   begin
      if not Was then
         Claimed := True;
      end if;
      Critical.Leave (Mask);
      Got := not Was;
   end Take;

   --  A single store of a Boolean is atomic on every target, so no
   --  critical section is needed to give the bus back.
   procedure Release is
   begin
      Claimed := False;
      Held    := False;
   end Release;

   --  Only the holder gets here, so Active_Config needs no guard. Waits for
   --  Is_Idle before reconfiguring; Wait = False means "do not wait" (the
   --  Try_Acquire form): not idle then is reported at once.
   procedure Configure (Cfg    : Config;
                        Wait   : Boolean;
                        Start  : Clock.Ticks;
                        Limit  : Clock.Ticks;
                        Ok     : out Boolean)
   is
      Idle_Now : Boolean;
      Now      : Clock.Ticks;
   begin
      Ok := True;
      if Cfg = Active_Config then
         return;
      end if;
      loop
         Idle_Now := Is_Idle;
         exit when Idle_Now;
         if not Wait then
            Ok := False;
            return;
         end if;
         Now := Clock.Now;
         if Now - Start >= Limit then
            Ok := False;
            return;
         end if;
      end loop;
      Apply (Cfg);
      Active_Config := Cfg;
   end Configure;

   procedure Acquire (Cfg : Config; Status : in out Status_Kind) is
      Start : constant Clock.Ticks := Clock.Now;
      Limit : constant Clock.Ticks := Ticks_For_Ms (Timeout_Ms);
      Got   : Boolean;
      Now   : Clock.Ticks;
   begin
      if Status /= Ok_Status then
         return;                             --  chained: skip if pending
      end if;
      loop
         Take (Got);
         exit when Got;
         if Timeout_Ms = 0 then
            Status := Busy_Status;
            return;
         end if;
         Now := Clock.Now;
         if Now - Start >= Limit then
            Status := Timed_Out_Status;
            return;
         end if;
      end loop;
      Held := True;
      Configure (Cfg, Timeout_Ms /= 0, Start, Limit, Got);
      if not Got then                        --  never became idle: give it
         Release;                            --  back, nothing was changed
         Status := (if Timeout_Ms = 0 then Busy_Status else Timed_Out_Status);
      end if;
   end Acquire;

   procedure Try_Acquire (Cfg : Config; Status : in out Status_Kind) is
      Got  : Boolean;
      Zero : constant Clock.Ticks := 0;
   begin
      if Status /= Ok_Status then
         return;
      end if;
      Take (Got);
      if not Got then
         Status := Busy_Status;
         return;
      end if;
      Held := True;
      Configure (Cfg, False, Zero, Zero, Got);
      if not Got then
         Release;
         Status := Busy_Status;
      end if;
   end Try_Acquire;

   function Is_Claimed return Boolean is
      Now : constant Boolean := Claimed;
   begin
      return Now;
   end Is_Claimed;

   package body Generic_Device_Claim
     with SPARK_Mode
   is
      procedure Acquire (Status : in out Status_Kind) is
      begin
         Bus_Claim.Acquire (Device_Config, Status);
      end Acquire;

      procedure Try_Acquire (Status : in out Status_Kind) is
      begin
         Bus_Claim.Try_Acquire (Device_Config, Status);
      end Try_Acquire;

      procedure Release is
      begin
         Bus_Claim.Release;
      end Release;
   end Generic_Device_Claim;

end Machine.Blocking.Bus_Claim;
