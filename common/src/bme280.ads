--  SPDX-License-Identifier: Apache-2.0
--
--  The sensor BME280 of Bosch for temperature, pressure and humidity, on I2C
--  or SPI. This driver identifies the chip, reads its calibration, makes one
--  measurement at a time, and calculates the temperature. Pressure and
--  humidity are there as the chip measures them.
--
--  Registers and formula: data sheet BST-BME280-DS002, chapters 4.2 and 5.3.

with BME280_Registers;
with HAL.Register_Bus;
with Interfaces;

generic
   with package Bus is new HAL.Register_Bus (<>);
package BME280
  with SPARK_Mode
is

   I2C_Address_Low  : constant HAL.I2C_Address := 16#76#;
   I2C_Address_High : constant HAL.I2C_Address := 16#77#;
   --  The pin SDO chooses between them

   type Calibration is record
      T1                             : Interfaces.Unsigned_16 := 0;
      T2, T3                         : Interfaces.Integer_16 := 0;
      P1                             : Interfaces.Unsigned_16 := 0;
      P2, P3, P4, P5, P6, P7, P8, P9 : Interfaces.Integer_16 := 0;
      H1, H3                         : Interfaces.Unsigned_8 := 0;
      H2, H4, H5                     : Interfaces.Integer_16 := 0;
      H6                             : Interfaces.Integer_8 := 0;
   end record;
   --  The names of the data sheet, without "dig_"

   type Measurement is record
      Pressure, Temperature : BME280_Registers.Bits_20 := 0;
      Humidity              : BME280_Registers.Bits_16 := 0;
   end record;
   --  As the chip sends them, not in a physical unit

   type Centidegrees is range -100_000 .. 100_000;
   --  Hundredths of a degree Celsius

   procedure Identify (Found : out Boolean; Status : out HAL.Bus_Status)
   with Post => (if Found then Status in HAL.Ok);
   --  Found: the device says that it is a BME280

   procedure Read_Calibration
     (Data : out Calibration; Status : out HAL.Bus_Status);

   procedure Start (Status : out HAL.Bus_Status);
   --  Starts one measurement of all three, with one sample each. It takes
   --  about 9 ms. Then the chip sleeps again.

   procedure Read_Busy (Busy : out Boolean; Status : out HAL.Bus_Status);
   --  Busy: the chip still measures. True if the bus has an error.

   procedure Read
     (Data : out Measurement; Status : out HAL.Bus_Status);
   --  The last measurement

   function Temperature
     (Data : Measurement; Chip : Calibration) return Centidegrees
   with Global => null;

end BME280;
