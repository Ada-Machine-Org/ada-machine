--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with Ada.Text_IO; use Ada.Text_IO;
with Machine;     use Machine;
with Machine.I2C; use Machine.I2C;
with Machine.GPIO.Generic_Digital_Out, Machine.GPIO.Generic_Digital_In;
with Machine.Blocking.Bitbang_I2C, Machine.Blocking.Generic_Delays;
with Mock_SHT30;  use Mock_SHT30;
with SHT3x.Sensor;

package body SHT3x_Checks
  with SPARK_Mode => Off     --  drives the non-SPARK Mock_SHT30
is
   package SDA_Out is new Machine.GPIO.Generic_Digital_Out (Set_SDA);
   package SDA_In  is new Machine.GPIO.Generic_Digital_In (Get_SDA);
   package SCL_Out is new Machine.GPIO.Generic_Digital_Out (Set_SCL);
   package SCL_In  is new Machine.GPIO.Generic_Digital_In (Get_SCL);
   package Wait    is new Machine.Blocking.Generic_Delays (Delay_Us, Delay_Ms);

   package Bus is new Machine.Blocking.Bitbang_I2C
     (SDA_Out, SDA_In, SCL_Out, SCL_In, Wait);
   package Sensor is new SHT3x.Sensor (Bus.As_Blocking, Wait);
   use type Sensor.Device_Status, SHT3x.Measurement, SHT3x.Celsius,
            SHT3x.Percent_RH, SHT3x.Status_Register;

   Passed : Boolean;

   procedure Check (Name : String; Ok : Boolean; Detail : String := "") is
   begin
      Put_Line ((if Ok then "PASS  " else "FAIL  ") & Name
                & (if Detail = "" then "" else ": " & Detail));
      Passed := Passed and then Ok;
   end Check;

   procedure Check_Driver is
      Air : constant SHT3x.Measurement :=
        (Temperature => 23.45, Humidity => 56.78);
      --  (23.45 + 45) / 175 * 65535 and 56.78 / 100 * 65535
      Raw_T : constant Word := 25_633;
      Raw_H : constant Word := 37_211;

      Status : Sensor.Device_Status;
      Result : SHT3x.Measurement;

      procedure Expect (Name : String; Want : Sensor.Device_Status;
                        Also : Boolean := True; Free : Boolean := True) is
      begin
         Check ("SHT30: " & Name,
                Status = Want and then Also and then Is_Bus_Free = Free
                and then Commands_Too_Early = 0,
                Status'Image
                & (if Status = Want then "" else ", want " & Want'Image)
                & (if Is_Bus_Free = Free then "" else ", bus not free")
                & (if Also then "" else ", wrong data")
                & (if Commands_Too_Early = 0 then "" else ", too early"));
      end Expect;

      procedure Begin_With (Kind : Fault; Fault_At : Byte_Number := 1) is
      begin
         Reset (Kind, Fault_At);
         Set_Air (Raw_T, Raw_H);
         Status := Sensor.Ok;
         Sensor.Initialize (SHT3x.At_44, Status);
      end Begin_With;

      Register : SHT3x.Status_Register;
      Began    : Microseconds;

      type Command_Table is array (Boolean, SHT3x.Repeatability) of Word;
      Commands : constant Command_Table :=
        (False => (16#2416#, 16#240B#, 16#2400#),
         True  => (16#2C10#, 16#2C0D#, 16#2C06#));
   begin
      Check ("SHT30: checksum of BEEF", SHT3x.CRC_8 (16#BE#, 16#EF#) = 16#92#);
      Check ("SHT30: conversion at both ends and in the middle",
             SHT3x.To_Celsius (0) = -45.0
             and then SHT3x.To_Celsius (65_535) = 130.0
             and then SHT3x.To_Celsius (26_214) = 25.0
             and then SHT3x.To_Percent_RH (0) = 0.0
             and then SHT3x.To_Percent_RH (65_535) = 100.0
             and then SHT3x.To_Percent_RH (32_768) = 50.0);

      Begin_With (None);
      Expect ("Initialize, was measuring with the heater on", Sensor.Ok,
              not Is_Heater_On);
      for Stretching in Boolean loop
         for Precision in SHT3x.Repeatability loop
            Began := Elapsed_Us;
            Sensor.Measure (Result, Status, Precision, Stretching);
            Expect ("Measure, " & Precision'Image
                    & (if Stretching then ", clock stretching" else "")
                    & "," & Microseconds'Image (Elapsed_Us - Began)
                    & " us",
                    Sensor.Ok,
                    Result = Air
                    and then Last_Command = Commands (Stretching, Precision));
         end loop;
      end loop;

      Sensor.Set_Heater (True, Status);
      Sensor.Read_Status (Register, Status);
      Expect ("heater on", Sensor.Ok,
              Is_Heater_On and then Register.Heater_On
              and then Register.Reset_Detected);
      Sensor.Set_Heater (False, Status);
      Sensor.Clear_Status (Status);
      Sensor.Read_Status (Register, Status);
      Expect ("heater off, status cleared", Sensor.Ok,
              not Is_Heater_On and then Register = SHT3x.To_Status (0, 0));

      Reset;
      Status := Sensor.Ok;
      Sensor.Initialize (SHT3x.At_45, Status);
      Expect ("wrong address", Sensor.Not_Found,
              Sensor.Last_Bus_Status = Nack_Address);
      Sensor.Measure (Result, Status);
      Expect ("Measure after that does nothing", Sensor.Not_Found,
              Result = SHT3x.No_Measurement and then Starts = 1);
      Begin_With (Absent);
      Expect ("no sensor", Sensor.Not_Found);
      Begin_With (Nack_On_Byte, 2);
      Expect ("command refused", Sensor.Command_Refused);
      Begin_With (Reset_Ignored);
      Expect ("reset without effect", Sensor.Command_Refused);
      Begin_With (SCL_Shorted);
      Expect ("SCL shorted", Sensor.Timed_Out, Free => False);
      Begin_With (SDA_Shorted);
      Expect ("SDA shorted", Sensor.Bus_Fault, Free => False);
      Begin_With (Hangs_Mid_Byte);
      Expect ("SDA held at the start", Sensor.Ok);

      for Kind in Bad_Temperature_CRC .. Bad_Humidity_CRC loop
         Begin_With (Kind);
         Sensor.Measure (Result, Status);
         Expect (Kind'Image, Sensor.Bad_Checksum,
                 Result = SHT3x.No_Measurement);
      end loop;
      Begin_With (Never_Ready);
      Sensor.Measure (Result, Status);
      Expect ("never ready", Sensor.Not_Ready,
              Result = SHT3x.No_Measurement);
      Begin_With (Never_Ready);
      Sensor.Measure (Result, Status, Clock_Stretching => True);
      Expect ("never ready, clock stretching", Sensor.Timed_Out,
              Result = SHT3x.No_Measurement, Free => False);
   end Check_Driver;

   procedure Run (All_Ok : out Boolean) is
   begin
      Passed := True;
      Check_Driver;
      All_Ok := Passed;
   end Run;
end SHT3x_Checks;
