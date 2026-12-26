--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with Ada.Text_IO; use Ada.Text_IO;
with Machine;        use Machine;
with Machine.I2C;    use Machine.I2C;
with Machine.Regmap;
with Mock_I2C_Bus;   use Mock_I2C_Bus;
with Mock_Critical;
with Shared_Bus;     use Shared_Bus;

package body Claim_Checks
  with SPARK_Mode => Off     --  prints; the instances are proved in Shared_Bus
is
   use type Machine.Regmap.Access_Status;
   use type Sensor.Device_Status, Sensor.Celsius;

   procedure Run (All_Ok : out Boolean) is
      Ok_So_Far : Boolean := True;

      procedure Check (Name : String; Got, Want : String; Ok : Boolean) is
      begin
         Put_Line ((if Ok then "PASS  " else "FAIL  ") & "Bus claim: " & Name
                   & ": got " & Got & ", want " & Want);
         Ok_So_Far := Ok_So_Far and then Ok;
      end Check;

      function Speed_Of (A : Address_7_Bit) return Bus_Speed is
        (if A = BME280_Address then Sensor_Config.Speed
         else Scratch_Config.Speed);

      --  Walk the trace: claims never nest or overlap (no interleaving), every
      --  transfer runs inside a claim of its own device and at that device's
      --  speed, every claim is released, and the arbiter reconfigured the bus
      --  exactly when the claimant's speed differed from the active one.
      procedure Check_Trace (Name : String; Transfers_Want : Natural := 0) is
         Owner     : Address_7_Bit := 0;
         Owned     : Boolean := False;
         Transfers : Natural := 0;
         Active    : Bus_Speed := Standard_Mode;
         Switches  : Natural := 0;
         Problem   : Natural := 0;           --  index of the first bad entry
      begin
         for I in 1 .. Trace_Length loop
            declare
               E : constant Trace_Entry := Trace_At (I);
            begin
               case E.Kind is
                  when Claim =>
                     if Owned then
                        Problem := I;
                     end if;
                     Owned := True;
                     Owner := E.Address;
                     if Speed_Of (E.Address) /= Active then
                        Switches := Switches + 1;
                        Active   := Speed_Of (E.Address);
                     end if;
                  when Transfer =>
                     Transfers := Transfers + 1;
                     if not Owned or else Owner /= E.Address
                       or else E.Speed /= Speed_Of (E.Address)
                     then
                        Problem := I;
                     end if;
                  when Unclaim =>
                     if not Owned or else Owner /= E.Address then
                        Problem := I;
                     end if;
                     Owned := False;
               end case;
            end;
            exit when Problem /= 0;
         end loop;
         Check (Name & ": claims well-nested, transfers inside own claim",
                (if Problem /= 0 then "entry" & Problem'Image
                 elsif Owned then "claim left open" else "ok"), "ok",
                Problem = 0 and then not Owned);
         if Transfers_Want > 0 then
            Check (Name & ": transfers seen", Transfers'Image,
                   Transfers_Want'Image, Transfers = Transfers_Want);
         end if;
         Check (Name & ": reconfigured only on a speed change",
                Speed_Changes'Image, Switches'Image, Speed_Changes = Switches);
      end Check_Trace;

      procedure Check_Released (Name : String) is
         Claimed_Now : constant Boolean := Arbiter.Is_Claimed;
         Depth       : constant Integer := Mock_Critical.Depth;
      begin
         Check (Name & ": bus released", Claimed_Now'Image, "FALSE",
                not Claimed_Now);
         Check (Name & ": critical sections balanced", Depth'Image, "0",
                Depth = 0);
      end Check_Released;

      S    : Sensor.Device_Status := Sensor.Ok;
      M    : Sensor.Measurement;
      A    : Machine.Regmap.Access_Status := Machine.Regmap.Ok;
      T    : Transaction_Status := Ok;
      Data : Byte_Array (1 .. 1);
   begin
      --  1. Two drivers, interleaved call by call, one arbiter.
      Reset_Trace;
      Sensor.Initialize (S);
      Scratch.Write_Reg (16#10#, 16#AB#, A);
      Sensor.Configure (Status => S);
      Scratch.Read_Regs (16#10#, Data, A);
      Sensor.Measure (M, S);
      Check ("two drivers: BME280 status", S'Image, "OK", S = Sensor.Ok);
      Check ("two drivers: BME280 temperature", M.Temperature'Image, "25.08",
             S = Sensor.Ok and then M.Temperature = 25.08);
      Check ("two drivers: second device status", A'Image, "OK",
             A = Machine.Regmap.Ok);
      Check ("two drivers: second device read back", Data (1)'Image, "171",
             Data (1) = 16#AB#);
      Check_Trace ("two drivers");
      Check ("two drivers: the arbiter did reconfigure",
             Speed_Changes'Image, "> 0", Speed_Changes > 0);
      Check_Released ("two drivers");

      --  2. A held bus. An "ISR" takes the claim and keeps it.
      Arbiter.Try_Acquire (Scratch_Config, T);
      Check ("held: ISR claim granted", T'Image, "OK", T = Ok);
      Reset_Trace;
      A := Machine.Regmap.Ok;
      Scratch.Write_Reg (16#11#, 16#01#, A);
      Check ("held: blocking access times out", A'Image, "TIMED_OUT",
             A = Machine.Regmap.Timed_Out);
      S := Sensor.Ok;
      Sensor.Measure (M, S);
      Check ("held: BME280 reports it", S'Image, "TIMED_OUT",
             S = Sensor.Timed_Out);
      A := Machine.Regmap.Ok;
      Scratch_From_ISR.Write_Reg (16#11#, 16#01#, A);
      Check ("held: ISR-side access is refused at once", A'Image, "BUSY",
             A = Machine.Regmap.Busy);
      T := Ok;
      Arbiter.Try_Acquire (Scratch_Config, T);
      Check ("held: second Try_Acquire", T'Image, "BUSY", T = Busy);
      Check_Trace ("held", Transfers_Want => 0);
      declare
         Held_Now : constant Boolean := Arbiter.Is_Claimed;
      begin
         Check ("held: still claimed by the ISR", Held_Now'Image, "TRUE",
                Held_Now);
      end;
      Arbiter.Release;
      A := Machine.Regmap.Ok;
      Scratch.Write_Reg (16#11#, 16#01#, A);
      Check ("held: access after the ISR released", A'Image, "OK",
             A = Machine.Regmap.Ok);
      Check_Released ("held");

      --  3. A failed transfer still releases the bus (§7.1 rule 8).
      Reset_Trace;
      Fail_Next (Nack_Address);
      A := Machine.Regmap.Ok;
      Scratch.Write_Reg (16#12#, 16#02#, A);
      Check ("failed transfer: status", A'Image, "BUS_FAULT",
             A = Machine.Regmap.Bus_Fault);
      Check_Trace ("failed transfer", Transfers_Want => 1);
      Check_Released ("failed transfer");
      S := Sensor.Ok;
      Sensor.Initialize (S);
      Sensor.Measure (M, S);
      Check ("failed transfer: the other driver carries on", S'Image, "OK",
             S = Sensor.Ok);

      --  4. A pending error skips the claim altogether (§7.1 rule 1).
      Reset_Trace;
      A := Machine.Regmap.Bus_Fault;
      Scratch.Write_Reg (16#13#, 16#03#, A);
      Check ("chained: nothing claimed", Trace_Length'Image, "0",
             Trace_Length = 0 and then A = Machine.Regmap.Bus_Fault);

      All_Ok := Ok_So_Far;
   end Run;
end Claim_Checks;
