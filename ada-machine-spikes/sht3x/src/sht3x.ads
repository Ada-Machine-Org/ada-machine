--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  SHT3x -- Sensirion's temperature and humidity sensors SHT30, SHT31 and
--  SHT35, which differ in accuracy only. Here: the types, the checksum and
--  the conversion; the driver is SHT3x.Sensor.
--  Source: "Datasheet SHT3x-DIS", version 7.1, December 2025.
with Machine; use Machine;
with Machine.I2C;

package SHT3x
  with Pure, SPARK_Mode
is
   --  The sensor's pin ADDR selects one of two addresses: low, high.
   type Device_Address is (At_44, At_45);
   function To_Bus (Address : Device_Address) return Machine.I2C.Address_7_Bit
   is (case Address is
          when At_44 => 16#44#,
          when At_45 => 16#45#);

   --  More repeatability takes longer: 4, 6, 15 ms at most (table 4).
   type Repeatability is (Low, Medium, High);

   type Celsius    is delta 0.01 range -45.00 .. 130.00 with Small => 0.01;
   type Percent_RH is delta 0.01 range 0.00 .. 100.00   with Small => 0.01;
   type Measurement is record
      Temperature : Celsius;
      Humidity    : Percent_RH;
   end record;
   No_Measurement : constant Measurement := (0.0, 0.0);

   --  Section 4.13, rounded to the nearest hundredth. The formula reaches
   --  beyond what the sensor measures (-40 .. 125 degrees).
   type Raw_Value is range 0 .. 65_535;
   function To_Celsius (Raw : Raw_Value) return Celsius;
   function To_Percent_RH (Raw : Raw_Value) return Percent_RH;

   --  Section 4.11.
   type Status_Register is record
      Alert_Pending     : Boolean;
      Heater_On         : Boolean;
      Humidity_Alert    : Boolean;
      Temperature_Alert : Boolean;
      Reset_Detected    : Boolean;     --  since the last Clear_Status
      Command_Refused   : Boolean;     --  the last command
      Checksum_Failed   : Boolean;     --  of the last data written to it
   end record;
   function To_Status (High, Low : Byte) return Status_Register;

   --  The checksum that follows every two bytes, section 4.12.
   function CRC_8 (High, Low : Byte) return Byte;
end SHT3x;
