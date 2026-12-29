--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with Ada.Real_Time; use Ada.Real_Time;

package body Mock_Tasking_Port
  with SPARK_Mode => Off     --  plain test double
is
   protected Port is
      procedure Apply (Cfg : Machine.SPI.Config);
      function Is_Idle return Boolean;
      procedure Frame_Sent (Shift_Us : Natural);
      procedure Hold_Busy (Busy : Boolean);
      procedure Enter (Dev : Peer);
      procedure Leave (Dev : Peer);
      procedure Reset;
      function Applies return Natural;
      function Active_Format return Machine.SPI.Frame_Format;
      function Overlaps return Natural;
      function Violations return Natural;
   private
      Shifting_Until : Time := Time_First;
      Held_Busy      : Boolean := False;
      Inside         : Natural := 0;
      N_Applies      : Natural := 0;
      N_Overlaps     : Natural := 0;
      N_Violations   : Natural := 0;
      Format         : Machine.SPI.Frame_Format := Machine.SPI.Motorola;
   end Port;

   protected body Port is
      function Is_Idle return Boolean is
        (not Held_Busy and then Clock >= Shifting_Until);

      procedure Apply (Cfg : Machine.SPI.Config) is
      begin
         if not Is_Idle then
            N_Violations := N_Violations + 1;   --  switched under a frame
         end if;
         N_Applies := N_Applies + 1;
         Format    := Cfg.Format;
      end Apply;

      procedure Frame_Sent (Shift_Us : Natural) is
      begin
         Shifting_Until := Clock + Microseconds (Shift_Us);
      end Frame_Sent;

      procedure Hold_Busy (Busy : Boolean) is
      begin
         Held_Busy := Busy;
      end Hold_Busy;

      procedure Enter (Dev : Peer) is
         pragma Unreferenced (Dev);
      begin
         if Inside /= 0 then
            N_Overlaps := N_Overlaps + 1;
         end if;
         Inside := Inside + 1;
      end Enter;

      procedure Leave (Dev : Peer) is
         pragma Unreferenced (Dev);
      begin
         Inside := Inside - 1;
      end Leave;

      procedure Reset is
      begin
         N_Applies := 0; N_Overlaps := 0; N_Violations := 0;
         Held_Busy := False; Shifting_Until := Time_First;
      end Reset;

      function Applies return Natural is (N_Applies);
      function Active_Format return Machine.SPI.Frame_Format is (Format);
      function Overlaps return Natural is (N_Overlaps);
      function Violations return Natural is (N_Violations);
   end Port;

   procedure Apply (Cfg : Machine.SPI.Config) is
   begin
      Port.Apply (Cfg);
   end Apply;

   function Is_Idle return Boolean is (Port.Is_Idle);

   procedure Frame_Sent (Shift_Us : Natural) is
   begin
      Port.Frame_Sent (Shift_Us);
   end Frame_Sent;

   procedure Hold_Busy (Busy : Boolean) is
   begin
      Port.Hold_Busy (Busy);
   end Hold_Busy;

   procedure Enter (Dev : Peer) is
   begin
      Port.Enter (Dev);
   end Enter;

   procedure Leave (Dev : Peer) is
   begin
      Port.Leave (Dev);
   end Leave;

   procedure Reset is
   begin
      Port.Reset;
   end Reset;

   function Applies return Natural is (Port.Applies);
   function Active_Format return Machine.SPI.Frame_Format is
     (Port.Active_Format);
   function Overlaps return Natural is (Port.Overlaps);
   function Violations return Natural is (Port.Violations);
end Mock_Tasking_Port;
