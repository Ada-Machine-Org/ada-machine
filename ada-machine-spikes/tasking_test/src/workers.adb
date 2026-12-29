--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with Ada.Real_Time;               use Ada.Real_Time;
with Ada.Synchronous_Task_Control; use Ada.Synchronous_Task_Control;
with Machine.SPI;                 use Machine.SPI;
with Tasking_Bus;

package body Workers is

   type Counts is array (Peer) of Natural;

   protected Results is
      procedure Set_Scenario (S : Scenario);
      function Current return Scenario;
      procedure Done;
      procedure Failed;
      procedure Mismatch;
      procedure Got (Dev : Peer);
      procedure Log (Dev : Peer);
      procedure Prober (Ceiling_Error, High_Ok : Boolean);
      procedure Clear;
      function N_Finished return Natural;
      function N_Failures return Natural;
      function N_Mismatches return Natural;
      function N_Granted (Dev : Peer) return Natural;
      function Logged return String;
      function P_Ceiling_Error return Boolean;
      function P_High_Ok return Boolean;
   private
      Phase        : Scenario := Stress;
      Finished_N   : Natural := 0;
      Failures_N   : Natural := 0;
      Mismatches_N : Natural := 0;
      Grants       : Counts := (others => 0);
      Log_Buf      : String (1 .. 64) := (others => ' ');
      Log_Len      : Natural := 0;
      Ceiling_Err  : Boolean := False;
      High_Ok      : Boolean := False;
   end Results;

   protected body Results is
      procedure Set_Scenario (S : Scenario) is
      begin
         Phase := S;
      end Set_Scenario;
      function Current return Scenario is (Phase);
      procedure Done is
      begin
         Finished_N := Finished_N + 1;
      end Done;
      procedure Failed is
      begin
         Failures_N := Failures_N + 1;
      end Failed;
      procedure Mismatch is
      begin
         Mismatches_N := Mismatches_N + 1;
      end Mismatch;
      procedure Got (Dev : Peer) is
      begin
         Grants (Dev) := Grants (Dev) + 1;
      end Got;
      procedure Log (Dev : Peer) is
         Name : constant String :=
           (if Log_Len = 0 then "" else ",") & Peer'Image (Dev);
      begin
         if Log_Len + Name'Length <= Log_Buf'Last then
            Log_Buf (Log_Len + 1 .. Log_Len + Name'Length) := Name;
            Log_Len := Log_Len + Name'Length;
         end if;
      end Log;
      procedure Prober (Ceiling_Error, High_Ok : Boolean) is
      begin
         Ceiling_Err := Ceiling_Error;
         Results.High_Ok := High_Ok;
      end Prober;
      procedure Clear is
      begin
         Finished_N := 0; Failures_N := 0; Mismatches_N := 0;
         Grants := (others => 0); Log_Len := 0;
         Ceiling_Err := False; High_Ok := False;
      end Clear;
      function N_Finished return Natural is (Finished_N);
      function N_Failures return Natural is (Failures_N);
      function N_Mismatches return Natural is (Mismatches_N);
      function N_Granted (Dev : Peer) return Natural is (Grants (Dev));
      function Logged return String is (Log_Buf (1 .. Log_Len));
      function P_Ceiling_Error return Boolean is (Ceiling_Err);
      function P_High_Ok return Boolean is (High_Ok);
   end Results;

   Go       : array (Peer) of Suspension_Object;
   Go_Probe : Suspension_Object;

   --  Stress: Acquire through the per-device view (as a driver would),
   --  check the port is in this device's interface, "send" for a while
   --  so the others queue, leave the frame shifting out, Release.
   procedure One_Round (Dev : Peer) is
      Status : Transaction_Status := Ok;
   begin
      case Dev is
         when Sensor  => Tasking_Bus.Sensor_Claim.Acquire (Status);
         when Display => Tasking_Bus.Display_Claim.Acquire (Status);
         when Radio   => Tasking_Bus.Radio_Claim.Acquire (Status);
      end case;
      if Status /= Ok then
         Results.Failed;
         return;
      end if;
      Mock_Tasking_Port.Enter (Dev);
      Results.Got (Dev);
      if Mock_Tasking_Port.Active_Format /= Tasking_Bus.Cfg_Of (Dev).Format then
         Results.Mismatch;
      end if;
      delay until Clock + Microseconds (50);
      Mock_Tasking_Port.Frame_Sent (Shift_Us => 30);
      Mock_Tasking_Port.Leave (Dev);
      case Dev is
         when Sensor  => Tasking_Bus.Sensor_Claim.Release;
         when Display => Tasking_Bus.Display_Claim.Release;
         when Radio   => Tasking_Bus.Radio_Claim.Release;
      end case;
   end One_Round;

   procedure Order_Round (Dev : Peer) is
      Status : Transaction_Status := Ok;
   begin
      Tasking_Bus.Order.Acquire (Dev, Tasking_Bus.Cfg_Of (Dev), Status);
      if Status /= Ok then
         Results.Failed;
         return;
      end if;
      Results.Log (Dev);
      Tasking_Bus.Order.Release (Dev);
   end Order_Round;

   task type Worker (Dev : Peer);

   task body Worker is
   begin
      loop
         Suspend_Until_True (Go (Dev));
         case Results.Current is
            when Stress =>
               for I in 1 .. Rounds loop
                  One_Round (Dev);
               end loop;
            when Order =>
               Order_Round (Dev);
            when Ceiling =>
               null;
         end case;
         Results.Done;
      end loop;
   end Worker;

   --  Above System.Default_Priority: legal under the default ceiling
   --  (System.Priority'Last), a ceiling violation under Low_Ceiling.
   task Prober with Priority => Prober_Priority;

   task body Prober is
      High_Ok       : Boolean := False;
      Ceiling_Error : Boolean := False;
      Status        : Transaction_Status;
   begin
      loop
         Suspend_Until_True (Go_Probe);
         Status := Ok;
         Tasking_Bus.Short.Try_Acquire (Radio, Tasking_Bus.Cfg_Motorola, Status);
         High_Ok := Status = Ok;
         if High_Ok then
            Tasking_Bus.Short.Release (Radio);
         end if;
         begin
            Status := Ok;
            Tasking_Bus.Low_Ceiling.Try_Acquire
              (Radio, Tasking_Bus.Cfg_Motorola, Status);
            Ceiling_Error := False;
         exception
            when Program_Error =>
               Ceiling_Error := True;
         end;
         Results.Prober (Ceiling_Error, High_Ok);
         Results.Done;
      end loop;
   end Prober;

   Sensor_Worker  : Worker (Sensor);
   Display_Worker : Worker (Display);
   Radio_Worker   : Worker (Radio);

   procedure Start (S : Scenario; Who : Peer) is
   begin
      Results.Set_Scenario (S);
      Set_True (Go (Who));
   end Start;

   procedure Start_Prober is
   begin
      Results.Set_Scenario (Ceiling);
      Set_True (Go_Probe);
   end Start_Prober;

   function Finished return Natural is (Results.N_Finished);
   function Failures return Natural is (Results.N_Failures);
   function Mismatches return Natural is (Results.N_Mismatches);
   function Granted (Dev : Peer) return Natural is (Results.N_Granted (Dev));
   function Order_Log return String is (Results.Logged);
   function Prober_Ceiling_Error return Boolean is (Results.P_Ceiling_Error);
   function Prober_High_Ok return Boolean is (Results.P_High_Ok);

   procedure Clear is
   begin
      Results.Clear;
   end Clear;
end Workers;
