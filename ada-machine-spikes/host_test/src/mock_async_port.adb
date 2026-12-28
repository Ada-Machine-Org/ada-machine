--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with Ada.Text_IO; use Ada.Text_IO;

package body Mock_Async_Port
  with SPARK_Mode => Off     --  plain test double
is
   Idle_Now     : Boolean := True;
   Log          : array (1 .. 32) of Peer := (others => Sensor);
   N_Grants     : Natural := 0;
   N_Applies    : Natural := 0;
   N_Violations : Natural := 0;
   Format       : Machine.SPI.Frame_Format := Machine.SPI.Motorola;

   procedure Violation (What : String) is
   begin
      N_Violations := N_Violations + 1;
      Put_Line ("      Mock_Async_Port violation: " & What);
   end Violation;

   procedure Apply (Cfg : Machine.SPI.Config) is
   begin
      if not Idle_Now then
         Violation ("Apply while a frame is still shifting out");
      end if;
      N_Applies := N_Applies + 1;
      Format    := Cfg.Format;
   end Apply;

   function Is_Idle return Boolean is (Idle_Now);

   procedure On_Grant (Dev : Peer) is
   begin
      if N_Grants < Log'Last then
         N_Grants := N_Grants + 1;
         Log (N_Grants) := Dev;
      end if;
   end On_Grant;

   procedure Set_Idle (Idle : Boolean) is
   begin
      Idle_Now := Idle;
   end Set_Idle;

   procedure Reset is
   begin
      N_Grants := 0; N_Applies := 0; N_Violations := 0;
   end Reset;

   function Grants return Natural is (N_Grants);
   function Grant (N : Positive) return Peer is (Log (N));
   function Applies return Natural is (N_Applies);
   function Active_Format return Machine.SPI.Frame_Format is (Format);
   function Violations return Natural is (N_Violations);
end Mock_Async_Port;
