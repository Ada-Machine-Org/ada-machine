--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with Ada.Text_IO; use Ada.Text_IO;
with Machine.Generic_Clock;
with MQ2.Sensor;

package body MQ2_Checks
  with SPARK_Mode => Off
is
   use type MQ2.Ratio, MQ2.Resistance, MQ2.Seconds;

   --  A clock like the ESP8266's: 5 MHz, 32 bits.
   type Ticks is mod 2**32;
   Time : Ticks := Ticks'Last - 7;        --  wraps around right away
   function Now return Ticks is (Time);
   procedure Pass_Seconds (S : MQ2.Seconds) is
   begin
      Time := Time + Ticks'Mod (S) * 5_000_000;
   end Pass_Seconds;
   package Clock is new Machine.Generic_Clock (Ticks, 5_000_000, Now);

   type Reading is range 0 .. 1023;
   Rs       : Long_Float := 50_000.0;     --  the sensor now, in ohms
   Is_Alive : Boolean := True;            --  the ADC

   --  5 V, 5 kOhm, a divider 40k/10k down to an ADC with 1 V full scale.
   Wiring : constant MQ2.Circuit :=
     (Supply => 5_000, Load => 5_000, Upper => 40_000, Lower => 10_000,
      Full_Scale => 1_000);

   procedure Read (Value : out Reading; Valid : out Boolean) is
      Output : constant Long_Float := 5.0 * 5_000.0 / (5_000.0 + Rs);
      At_Pin : constant Long_Float := Output * 10_000.0 / 50_000.0;
   begin
      Value := Reading
        (Long_Float'Min (Long_Float'Floor (At_Pin * 1023.0 + 0.5), 1023.0));
      Valid := Is_Alive;
   end Read;

   package Sensor is new MQ2.Sensor
     (Reading => Reading, Read => Read, Clock => Clock, Wiring => Wiring,
      Warm_Up => 24 * 3_600);
   use type Sensor.Sensor_Status;

   procedure Run (All_Ok : out Boolean) is
      Status : Sensor.Sensor_Status;
      Value  : MQ2.Ratio;
      Found  : MQ2.Resistance;

      procedure Check (Name : String; Ok : Boolean; Detail : String := "") is
      begin
         Put_Line ((if Ok then "PASS  " else "FAIL  ") & "MQ-2: " & Name
                   & (if Detail = "" then "" else ": " & Detail));
         All_Ok := All_Ok and then Ok;
      end Check;

      procedure Measure (Name : String; Want : Sensor.Sensor_Status;
                         Low, High : MQ2.Ratio := MQ2.Ratio'Last) is
      begin
         Status := Sensor.Ok;
         Sensor.Measure (Value, Status);
         Check (Name, Status = Want and then Value in Low .. High,
                Status'Image & "," & Value'Image);
      end Measure;
   begin
      All_Ok := True;
      Sensor.Start;
      Measure ("cold", Sensor.Warming_Up);
      Status := Sensor.Ok;
      Sensor.Calibrate (Status);
      Check ("no calibration while cold",
             Status = Sensor.Warming_Up and then not Sensor.Is_Calibrated);

      --  24 hours are 100 turns of the clock.
      for Step in 1 .. 86_400 / 800 - 1 loop
         Pass_Seconds (800);
         Sensor.Poll;
      end loop;
      Pass_Seconds (799);
      Measure ("one second before the end of the warm-up", Sensor.Warming_Up);
      Check ("one second left", Sensor.Warm_Up_Left = 1,
             Sensor.Warm_Up_Left'Image);
      Pass_Seconds (1);
      Measure ("warm, not calibrated", Sensor.Not_Calibrated);

      --  10 bits: at 50 kOhm, one step of the ADC is 1.2 %.
      for Ohms in 1 .. 4 loop
         Rs := (case Ohms is when 1 => 1_000.0, when 2 => 5_000.0,
                             when 3 => 20_000.0, when others => 50_000.0);
         Status := Sensor.Ok;
         Sensor.Measure_Resistance (Found, Status);
         Check ("resistance" & MQ2.Resistance'Image (MQ2.Resistance (Rs)),
                Status = Sensor.Ok
                and then abs (Long_Float (Found) - Rs) < 0.013 * Rs,
                Found'Image);
      end loop;

      Sensor.Calibrate (Status);
      Check ("calibration at 50 kOhm",
             Status = Sensor.Ok
             and then Sensor.Reference in 5_000 .. 5_200,
             Status'Image & Sensor.Reference'Image);
      Measure ("clean air", Sensor.Ok, 9.7, 9.9);
      Rs := 25_000.0;
      Measure ("half the resistance", Sensor.Ok, 4.8, 5.0);
      Rs := 5_000.0;
      Measure ("a tenth", Sensor.Ok, 0.97, 0.99);
      --  The ratio does not depend on the load resistor's value, so an error
      --  there does no harm once the sensor is calibrated.

      Rs := 1.0E9;
      Measure ("no sensor, reading 0", Sensor.No_Signal);
      Rs := 0.0;
      Measure ("sensor shorted, reading 1023", Sensor.Saturated);
      Is_Alive := False;
      Measure ("the ADC does not answer", Sensor.ADC_Fault);
      Status := Sensor.Ok;
      Sensor.Calibrate (Status);
      Check ("a failed calibration keeps the old one",
             Status = Sensor.ADC_Fault
             and then Sensor.Reference in 5_000 .. 5_200);
      Is_Alive := True;

      Rs := 50_000.0;
      Sensor.Set_Reference (10_000);
      Measure ("with a stored reference", Sensor.Ok, 4.9, 5.1);
      Rs := 5.0E6;
      Measure ("far above the reference: the end of the range", Sensor.Ok,
               100.0, 100.0);
      Status := Sensor.Saturated;
      Sensor.Measure (Value, Status);
      Check ("nothing happens with an error pending",
             Status = Sensor.Saturated and then Value = MQ2.Ratio'Last);
      Sensor.Start;
      Measure ("cold again after Start", Sensor.Warming_Up);
   end Run;
end MQ2_Checks;
