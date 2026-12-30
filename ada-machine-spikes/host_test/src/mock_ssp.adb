--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with Ada.Text_IO; use Ada.Text_IO;

package body Mock_SSP
  with SPARK_Mode => Off     --  plain test double
is
   use Machine.SPI;
   use type Machine.GPIO.Level;

   Busy_Polls_After_Frame : constant := 3;

   Enabled   : Boolean := True;            --  enabled at start, Motorola
   Format    : Frame_Format := Motorola;
   Busy_Left : Natural := 0;
   Stuck_On  : Boolean := False;
   Pending   : Transaction_Status := Ok;
   CS_A, CS_B : Machine.GPIO.Level := Machine.GPIO.High;

   Files : array (Boolean) of Byte_Array (1 .. 16) := (others => (others => 0));
   --  False = device A, True = device B

   N_Switches, N_Disables, N_Exchanges, N_Violations : Natural := 0;

   procedure Violation (What : String) is
   begin
      N_Violations := N_Violations + 1;
      Put_Line ("      Mock_SSP violation: " & What);
   end Violation;

   function Is_Idle return Boolean is
   begin
      if Stuck_On then
         return False;
      end if;
      if Busy_Left > 0 then
         Busy_Left := Busy_Left - 1;          --  each poll lets time pass
         return False;
      end if;
      return True;
   end Is_Idle;

   procedure Disable is
   begin
      if Busy_Left > 0 or else Stuck_On then
         Violation ("Disable while a frame is still shifting out");
      end if;
      Enabled    := False;
      N_Disables := N_Disables + 1;
   end Disable;

   procedure Enable (Cfg : Config) is
   begin
      if Enabled then
         Violation ("Enable while enabled");
      end if;
      Enabled := True;
      Format  := Cfg.Format;
   end Enable;

   procedure Switch (Cfg : Config) is
   begin
      N_Switches := N_Switches + 1;
      Disable;
      Enable (Cfg);
   end Switch;

   procedure Exchange (TX         : Byte_Array;
                       RX         : out Byte_Array;
                       Timeout_Ms : Machine.Milliseconds;
                       Status     : in out Transaction_Status)
   is
      pragma Unreferenced (Timeout_Ms);
      Dev  : Boolean;
      Want : Frame_Format;
      Reg  : Natural;
   begin
      RX := (others => 0);
      if Status /= Ok then
         return;
      end if;
      N_Exchanges := N_Exchanges + 1;
      Busy_Left := Busy_Polls_After_Frame;
      if Pending /= Ok then
         Status  := Pending;
         Pending := Ok;
         return;
      end if;
      if (CS_A = Machine.GPIO.Low) = (CS_B = Machine.GPIO.Low) then
         Violation ("not exactly one chip select asserted");
         Status := Other_Error;
         return;
      end if;
      Dev  := CS_B = Machine.GPIO.Low;
      Want := (if Dev then TI_SSP else Motorola);
      if not Enabled or else Format /= Want then
         Violation ("transfer in the wrong interface for the device");
         Status := Other_Error;
         return;
      end if;
      Reg := Natural (TX (TX'First) and 16#0F#) + 1;
      if (TX (TX'First) and 16#80#) /= 0 then              --  read burst
         for I in TX'First + 1 .. TX'Last loop
            RX (RX'First + (I - TX'First)) :=
              Files (Dev) ((Reg + I - TX'First - 2) mod 16 + 1);
         end loop;
      else
         for I in TX'First + 1 .. TX'Last loop             --  write
            Files (Dev) ((Reg + I - TX'First - 2) mod 16 + 1) := TX (I);
         end loop;
      end if;
   end Exchange;

   procedure Set_CS_A (To : Machine.GPIO.Level) is
   begin
      CS_A := To;
   end Set_CS_A;

   procedure Set_CS_B (To : Machine.GPIO.Level) is
   begin
      CS_B := To;
   end Set_CS_B;

   procedure Fail_Next (S : Transaction_Status) is
   begin
      Pending := S;
   end Fail_Next;

   procedure Set_Stuck (Stuck : Boolean) is
   begin
      Stuck_On := Stuck;
   end Set_Stuck;

   procedure Reset_Counts is
   begin
      N_Switches := 0; N_Disables := 0; N_Exchanges := 0; N_Violations := 0;
   end Reset_Counts;

   function Switches   return Natural is (N_Switches);
   function Disables   return Natural is (N_Disables);
   function Exchanges  return Natural is (N_Exchanges);
   function Violations return Natural is (N_Violations);
   function Active_Format return Frame_Format is (Format);
end Mock_SSP;
