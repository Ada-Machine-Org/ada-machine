--  SPDX-License-Identifier: Apache-2.0
--
with BME280;
with HAL;

procedure BME280_Check
  with SPARK_Mode
is
   use type HAL.Bus_Status;

   package Sensor is new BME280 (Bus);

   procedure Fail (Step : String; Status : HAL.Bus_Status) is
   begin
      Put_Line
        ("BME280: "
         & Step
         & " "
         & (case Status is
              when HAL.Ok => "no",
              when HAL.No_Acknowledge => "no acknowledge",
              when HAL.Arbitration_Lost => "arbitration lost",
              when HAL.Bus_Error => "bus error",
              when HAL.Timeout => "timeout"));
   end Fail;

   Polls  : constant := 20_000;
   Status : HAL.Bus_Status;
   Found  : Boolean;
   Busy   : Boolean;
   Chip   : Sensor.Calibration;
   Data   : Sensor.Measurement;
   Value  : Sensor.Centidegrees;
begin
   Sensor.Identify (Found, Status);
   if not Found then
      Fail ("found", Status);
      return;
   end if;
   Put_Line ("BME280: found");

   Sensor.Read_Calibration (Chip, Status);
   if Status /= HAL.Ok then
      Fail ("calibration", Status);
      return;
   end if;
   Put_Line
     ("calibration:"
      & Chip.T1'Image
      & Chip.T2'Image
      & Chip.H2'Image
      & Chip.H4'Image
      & Chip.H5'Image
      & Chip.H6'Image);

   Sensor.Start (Status);
   if Status /= HAL.Ok then
      Fail ("start", Status);
      return;
   end if;
   for Poll in 1 .. Polls loop
      Sensor.Read_Busy (Busy, Status);
      exit when Status /= HAL.Ok or else not Busy;
   end loop;
   if Status /= HAL.Ok or else Busy then
      Fail ("ready", Status);
      return;
   end if;

   Sensor.Read (Data, Status);
   if Status /= HAL.Ok then
      Fail ("read", Status);
      return;
   end if;
   Put_Line
     ("raw:"
      & Data.Pressure'Image
      & Data.Temperature'Image
      & Data.Humidity'Image);

   Value := Sensor.Temperature (Data, Chip);
   Put_Line ("temperature in 0.01 C:" & Value'Image);
end BME280_Check;
