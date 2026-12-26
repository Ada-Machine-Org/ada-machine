--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with Ada.Text_IO; use Ada.Text_IO;
with Machine;        use Machine;
with Machine.SPI;    use Machine.SPI;
with Machine.Regmap;
with Machine.UART.Generic_Modem_Lines;
with Mock_SSP;
with Mock_Critical;
with Shared_SSP;     use Shared_SSP;

package body Interface_Checks
  with SPARK_Mode => Off     --  prints; the instances are proved in Shared_SSP
is
   use type Machine.Regmap.Access_Status;

   --  Generic_Modem_Lines has no implementation on any spike MCU (the
   --  ATmega328P has no modem lines; RP2040/STM32 have CTS/RTS only, which
   --  are flow control, a Config matter). This instantiation over a mock
   --  is the signature's conformance check for now.
   package Mock_Modem is
      procedure Set_RTS (Asserted : Boolean);
      procedure Set_DTR (Asserted : Boolean);
      function Get_CTS return Boolean;
      function Get_DSR return Boolean;
      function Get_DCD return Boolean;
      function Get_RI  return Boolean;
   end Mock_Modem;

   package body Mock_Modem is
      RTS, DTR : Boolean := False;
      procedure Set_RTS (Asserted : Boolean) is
      begin
         RTS := Asserted;
      end Set_RTS;
      procedure Set_DTR (Asserted : Boolean) is
      begin
         DTR := Asserted;
      end Set_DTR;
      function Get_CTS return Boolean is (RTS);   --  loopback wiring
      function Get_DSR return Boolean is (DTR);
      function Get_DCD return Boolean is (DTR);
      function Get_RI  return Boolean is (False);
   end Mock_Modem;

   package Modem_Check is new Machine.UART.Generic_Modem_Lines
     (Set_RTS => Mock_Modem.Set_RTS,
      Set_DTR => Mock_Modem.Set_DTR,
      Get_CTS => Mock_Modem.Get_CTS,
      Get_DSR => Mock_Modem.Get_DSR,
      Get_DCD => Mock_Modem.Get_DCD,
      Get_RI  => Mock_Modem.Get_RI);
   pragma Unreferenced (Modem_Check);

   procedure Run (All_Ok : out Boolean) is
      Ok_So_Far : Boolean := True;

      procedure Check (Name : String; Got, Want : String; Ok : Boolean) is
      begin
         Put_Line ((if Ok then "PASS  " else "FAIL  ") & "Interfaces: " & Name
                   & ": got " & Got & ", want " & Want);
         Ok_So_Far := Ok_So_Far and then Ok;
      end Check;

      procedure Check_Clean (Name : String) is
         Claimed_Now : constant Boolean := Arbiter.Is_Claimed;
         Bad         : constant Natural := Mock_SSP.Violations;
         Depth       : constant Integer := Mock_Critical.Depth;
      begin
         Check (Name & ": no interface violation seen by the port",
                Bad'Image, "0", Bad = 0);
         Check (Name & ": bus released", Claimed_Now'Image, "FALSE",
                not Claimed_Now);
         Check (Name & ": critical sections balanced", Depth'Image, "0",
                Depth = 0);
      end Check_Clean;

      A    : Machine.Regmap.Access_Status;
      T    : Transaction_Status;
      Data : Byte_Array (1 .. 1);
      N    : Natural;
      F    : Frame_Format;
   begin
      --  1. Two devices, two interfaces, interleaved access by access.
      Mock_SSP.Reset_Counts;
      A := Machine.Regmap.Ok;
      Dev_A.Write_Reg (16#01#, 16#A1#, A);      --  Motorola: no switch
      Dev_B.Write_Reg (16#01#, 16#B1#, A);      --  -> TI
      Dev_A.Read_Regs (16#01#, Data, A);        --  -> Motorola
      Check ("Tier B: device A reads its own register", Data (1)'Image,
             "161", A = Machine.Regmap.Ok and then Data (1) = 16#A1#);
      Dev_B.Read_Regs (16#01#, Data, A);        --  -> TI
      Check ("Tier B: device B reads its own register", Data (1)'Image,
             "177", A = Machine.Regmap.Ok and then Data (1) = 16#B1#);
      N := Mock_SSP.Switches;
      Check ("Tier B: interface switched on every change, and only then",
             N'Image, "3", N = 3);
      N := Mock_SSP.Disables;
      Check ("Tier B: each switch disabled the old interface first",
             N'Image, "3", N = 3);
      Check_Clean ("Tier B");

      --  Device B was last, so the port now runs TI.

      --  2. Busy while a transfer is active (the claim is held elsewhere).
      T := Ok;
      Arbiter.Try_Acquire (Config_B, T);         --  an ISR's transfer, on
      Check ("held: ISR claim granted", T'Image, "OK", T = Ok);  --  TI
      Mock_SSP.Reset_Counts;
      A := Machine.Regmap.Ok;
      Dev_B_From_ISR.Write_Reg (16#02#, 16#B2#, A);
      Check ("held: ISR-side access refused at once", A'Image, "BUSY",
             A = Machine.Regmap.Busy);
      A := Machine.Regmap.Ok;
      Dev_A.Write_Reg (16#02#, 16#A2#, A);
      Check ("held: blocking access times out", A'Image, "TIMED_OUT",
             A = Machine.Regmap.Timed_Out);
      N := Mock_SSP.Switches;
      Check ("held: no switch under a held claim", N'Image, "0", N = 0);
      Arbiter.Release;

      --  3. A switch needs the old interface idle, even without a holder:
      --  the ISR-form claim does not wait for it, and a port that never
      --  goes idle is never reconfigured; the claim is given back.
      T := Ok;
      Arbiter.Try_Acquire (Config_A, T);
      Check ("not idle: Try_Acquire refuses a switch at once", T'Image,
             "BUSY", T = Busy);
      Mock_SSP.Set_Stuck (True);
      Mock_SSP.Reset_Counts;
      A := Machine.Regmap.Ok;
      Dev_A.Write_Reg (16#03#, 16#A3#, A);
      Check ("not idle: switch times out", A'Image, "TIMED_OUT",
             A = Machine.Regmap.Timed_Out);
      N := Mock_SSP.Disables;
      Check ("not idle: old interface never disabled", N'Image, "0", N = 0);
      F := Mock_SSP.Active_Format;
      Check ("not idle: still the old interface", F'Image, "TI_SSP",
             F = TI_SSP);
      A := Machine.Regmap.Ok;
      Dev_B.Write_Reg (16#03#, 16#B3#, A);       --  same interface: no wait
      Check ("not idle: same-interface access needs no switch", A'Image,
             "OK", A = Machine.Regmap.Ok);
      Mock_SSP.Set_Stuck (False);
      Check_Clean ("not idle");

      --  4. A failed transaction releases the claim, and the next switch
      --  still tears the old interface down first (§7.1 rule 8).
      Mock_SSP.Reset_Counts;
      Mock_SSP.Fail_Next (Mode_Fault);
      A := Machine.Regmap.Ok;
      Dev_B.Write_Reg (16#04#, 16#B4#, A);
      Check ("failed: status", A'Image, "BUS_FAULT",
             A = Machine.Regmap.Bus_Fault);
      A := Machine.Regmap.Ok;
      Dev_A.Write_Reg (16#04#, 16#A4#, A);
      N := Mock_SSP.Disables;
      Check ("failed: next device switches, Disable first", N'Image, "1",
             A = Machine.Regmap.Ok and then N = 1);
      Check_Clean ("failed");

      All_Ok := Ok_So_Far;
   end Run;
end Interface_Checks;
