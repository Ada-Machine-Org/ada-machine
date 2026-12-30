--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Spike 6 main: measure temperature, humidity and gas about every two
--  seconds and report them over the serial port.
--
--  LED: a short flash per round while everything works, two for a problem
--  with the SHT30, three for one with the MQ-2, on all the time while there
--  seems to be gas. The MQ-2 is calibrated once after its warm-up, and again
--  while FLASH is pressed: in clean air, please.
--
--  No safety device, see MQ2.
with Machine.Log; use Machine.Log;
with SHT3x;
with MQ2;         use type MQ2.Ratio;
with Envy_Board;  use Envy_Board;
with Envy_Wiring;
with Test_Run;

procedure Main
  with SPARK_Mode
is
   use type Climate.Device_Status, Gas.Sensor_Status;

   type Flash_Count is range 1 .. 3;

   procedure Flash (Times : Flash_Count) is
   begin
      for I in 1 .. Times loop
         Set_LED (True);
         Delays.Delay_Ms (50);
         Set_LED (False);
         Delays.Delay_Ms (200);
      end loop;
   end Flash;

   Address     : SHT3x.Device_Address := SHT3x.At_44;
   Climate_Now : Climate.Device_Status := Climate.Not_Found;
   Air         : SHT3x.Measurement;

   --  After any failure the sensor is set up again, at the other address if
   --  nobody answered.
   procedure Do_Climate is
   begin
      if Climate_Now /= Climate.Ok then
         Climate_Now := Climate.Ok;
         Climate.Initialize (Address, Climate_Now);
      end if;
      Climate.Measure (Air, Climate_Now);
      if Climate_Now = Climate.Ok then
         Report_Climate (Air);
      else
         Report_Climate_Failure (Climate_Now);
         if Climate_Now = Climate.Not_Found then
            Address := (case Address is
                           when SHT3x.At_44 => SHT3x.At_45,
                           when SHT3x.At_45 => SHT3x.At_44);
         end if;
      end if;
   end Do_Climate;

   Gas_Now       : Gas.Sensor_Status := Gas.Ok;
   Is_Gas_There  : Boolean := False;

   procedure Do_Gas is
      Value   : MQ2.Ratio;
      Pressed : Boolean;
   begin
      Gas_Now      := Gas.Ok;
      Is_Gas_There := False;
      Pressed      := Is_Button_Pressed;
      if Pressed or else not Gas.Is_Calibrated then
         Gas.Calibrate (Gas_Now);
         if Gas_Now = Gas.Ok then
            Report (Info, Ev_Gas_Air, Arg (Gas.Reference));
         end if;
      end if;
      Gas.Measure (Value, Gas_Now);
      case Gas_Now is
         when Gas.Ok =>
            Report (Info, Ev_Gas_Ratio,
                    Arg (Hundredths (Value / MQ2.Ratio'(0.01))));
            Is_Gas_There := Value < Envy_Wiring.Gas_Noticed;
         when Gas.Warming_Up =>
            Report (Info, Ev_Gas_Warm_Up, Arg (Gas.Warm_Up_Left));
         when others =>
            Report (Warning, Ev_Gas_Fail, Gas.Sensor_Status'Pos (Gas_Now));
      end case;
   end Do_Gas;

begin
   Setup;

   --  Enabled is a static constant: nothing is left of this in a normal
   --  build.
   if Test_Run.Enabled then
      Test_Run.Run_And_Halt;
   end if;

   Gas.Start;
   loop
      Do_Climate;
      Do_Gas;
      if Is_Gas_There then
         Set_LED (True);
      elsif Climate_Now /= Climate.Ok then
         Flash (2);
      elsif Gas_Now not in Gas.Ok | Gas.Warming_Up then
         Flash (3);
      else
         Flash (1);
      end if;
      Delays.Delay_Ms (2_000);
   end loop;
end Main;
