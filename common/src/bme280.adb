--  SPDX-License-Identifier: Apache-2.0
--
with Ada.Unchecked_Conversion;
with BME280_Registers.MAP;

package body BME280
  with SPARK_Mode
is
   use BME280_Registers.MAP;
   use Interfaces;
   use type HAL.Bus_Status;
   use type HAL.Storage_Element;
   use type HAL.Storage_Offset;

   Chip_ID : constant := 16#60#;
   --  The BMP280, which has no humidity, has 16#58#

   --  Registers are bytes on the bus and records here. GNATprove accepts a
   --  conversion between them only if both types say their alignment, and the
   --  generated types do not say it. So each gets a type here that does.

   subtype Bytes_1 is HAL.Storage_Array (1 .. 1);
   type Bytes_2 is new HAL.Storage_Array (1 .. 2) with Alignment => 1;
   type Bytes_3 is new HAL.Storage_Array (1 .. 3) with Alignment => 1;

   type Humidity_Control is new CTRL_HUM_Register with Alignment => 1;
   type Control is new CTRL_MEAS_Register with Alignment => 1;
   type State is new STATUS_Register with Alignment => 1;
   type H4_H5 is new DIG_H4_H5_Register with Alignment => 1;
   type Pressure_Value is new PRESS_Register with Alignment => 1;
   type Temperature_Value is new TEMP_Register with Alignment => 1;
   type Humidity_Value is new HUM_Register with Alignment => 1;

   function To_Byte is new
     Ada.Unchecked_Conversion (Humidity_Control, HAL.Storage_Element);
   function To_Byte is new
     Ada.Unchecked_Conversion (Control, HAL.Storage_Element);
   function To_State is new
     Ada.Unchecked_Conversion (HAL.Storage_Element, State);
   function To_H4_H5 is new
     Ada.Unchecked_Conversion (HAL.Storage_Element, H4_H5);
   function To_Pressure is new
     Ada.Unchecked_Conversion (Bytes_3, Pressure_Value);
   function To_Temperature is new
     Ada.Unchecked_Conversion (Bytes_3, Temperature_Value);
   function To_Humidity is new
     Ada.Unchecked_Conversion (Bytes_2, Humidity_Value);

   function To_Signed is new
     Ada.Unchecked_Conversion (Unsigned_16, Integer_16);
   function To_Signed is new
     Ada.Unchecked_Conversion (HAL.Storage_Element, Integer_8);

   function Word (Low, High : HAL.Storage_Element) return Unsigned_16
   is (Unsigned_16 (Low) + 256 * Unsigned_16 (High));

   procedure Identify (Found : out Boolean; Status : out HAL.Bus_Status) is
      Data : Bytes_1;
   begin
      Bus.Read (ID_Address, Data, Status);
      Found := Status = HAL.Ok and then Data (1) = Chip_ID;
   end Identify;

   procedure Read_Calibration
     (Data : out Calibration; Status : out HAL.Bus_Status)
   is
      subtype Low_Block is
        HAL.Storage_Array (DIG_T1_LSB_Address .. DIG_H1_Address);
      subtype High_Block is
        HAL.Storage_Array (DIG_H2_LSB_Address .. DIG_H6_Address);

      Low  : Low_Block;
      High : High_Block;

      function Unsigned
        (Address : HAL.Storage_Offset) return Unsigned_16
      is (Word (Low (Address), Low (Address + 1)))
      with Pre => Address in DIG_T1_LSB_Address .. DIG_H1_Address - 1;

      function Signed (Address : HAL.Storage_Offset) return Integer_16
      is (To_Signed (Unsigned (Address)))
      with Pre => Address in DIG_T1_LSB_Address .. DIG_H1_Address - 1;

      --  Two numbers of 12 bits with a sign, in three bytes

      function Twelve
        (High_Bits : HAL.Storage_Element; Low_Bits : BME280_Registers.Bits_4)
         return Integer_16
      is (Integer_16 (To_Signed (High_Bits)) * 16 + Integer_16 (Low_Bits));
   begin
      Data := (others => <>);
      Bus.Read (DIG_T1_LSB_Address, Low, Status);
      if Status /= HAL.Ok then
         return;
      end if;
      Bus.Read (DIG_H2_LSB_Address, High, Status);
      if Status /= HAL.Ok then
         return;
      end if;
      Data :=
        (T1 => Unsigned (DIG_T1_LSB_Address),
         T2 => Signed (DIG_T2_LSB_Address),
         T3 => Signed (DIG_T3_LSB_Address),
         P1 => Unsigned (DIG_P1_LSB_Address),
         P2 => Signed (DIG_P2_LSB_Address),
         P3 => Signed (DIG_P3_LSB_Address),
         P4 => Signed (DIG_P4_LSB_Address),
         P5 => Signed (DIG_P5_LSB_Address),
         P6 => Signed (DIG_P6_LSB_Address),
         P7 => Signed (DIG_P7_LSB_Address),
         P8 => Signed (DIG_P8_LSB_Address),
         P9 => Signed (DIG_P9_LSB_Address),
         H1 => Unsigned_8 (Low (DIG_H1_Address)),
         H2 =>
           To_Signed
             (Word (High (DIG_H2_LSB_Address), High (DIG_H2_MSB_Address))),
         H3 => Unsigned_8 (High (DIG_H3_Address)),
         H4 =>
           Twelve
             (High (DIG_H4_MSB_Address),
              To_H4_H5 (High (DIG_H4_H5_Address)).H4_LSB),
         H5 =>
           Twelve
             (High (DIG_H5_MSB_Address),
              To_H4_H5 (High (DIG_H4_H5_Address)).H5_LSB),
         H6 => To_Signed (High (DIG_H6_Address)));
   end Read_Calibration;

   procedure Start (Status : out HAL.Bus_Status) is
   begin
      --  CTRL_HUM counts only after CTRL_MEAS is written
      Bus.Write
        (CTRL_HUM_Address,
         To_Byte (Humidity_Control'(OSRS_H => 1, others => <>)),
         Status);
      if Status = HAL.Ok then
         Bus.Write
           (CTRL_MEAS_Address,
            To_Byte
              (Control'(MODE => FORCED, OSRS_P => 1, OSRS_T => 1)),
            Status);
      end if;
   end Start;

   procedure Read_Busy (Busy : out Boolean; Status : out HAL.Bus_Status) is
      Data : Bytes_1;
   begin
      Bus.Read (STATUS_Address, Data, Status);
      Busy := Status /= HAL.Ok or else To_State (Data (1)).MEASURING;
   end Read_Busy;

   procedure Read
     (Data : out Measurement; Status : out HAL.Bus_Status)
   is
      --  In one transfer: then all values are of the same measurement
      Bytes : HAL.Storage_Array (PRESS_Address .. HUM_Address + 1);
   begin
      Bus.Read (PRESS_Address, Bytes, Status);
      Data :=
        (Pressure    =>
           To_Pressure
             (Bytes_3 (Bytes (PRESS_Address .. PRESS_Address + 2))).VALUE,
         Temperature =>
           To_Temperature
             (Bytes_3 (Bytes (TEMP_Address .. TEMP_Address + 2))).VALUE,
         Humidity    =>
           To_Humidity
             (Bytes_2 (Bytes (HUM_Address .. HUM_Address + 1))).Value);
   end Read;

   function Temperature
     (Data : Measurement; Chip : Calibration) return Centidegrees
   is
      --  The formula of the data sheet with integers, chapter 4.2.3. It has
      --  32 bits there, which is too small for some calibrations that the
      --  registers can hold; so these are 64. It shifts numbers with a sign
      --  to the right, which rounds down.

      function Down
        (Value : Integer_64; Divisor : Integer_64) return Integer_64
      is ((Value - Value mod Divisor) / Divisor)
      with
        Pre  => Divisor in 1 .. 2 ** 14 and then Value in -2 ** 40 .. 2 ** 40,
        Post =>
          Down'Result * Divisor in Value - Divisor + 1 .. Value;

      Raw    : constant Integer_64 := Integer_64 (Data.Temperature);
      T1     : constant Integer_64 := Integer_64 (Chip.T1);
      Coarse : constant Integer_64 range -2 ** 17 .. 2 ** 17 :=
        Raw / 8 - 2 * T1;
      Fine   : constant Integer_64 range -2 ** 16 .. 2 ** 16 := Raw / 16 - T1;
      First  : constant Integer_64 range -2 ** 21 .. 2 ** 21 :=
        Down (Coarse * Integer_64 (Chip.T2), 2 ** 11);
      Square : constant Integer_64 range 0 .. 2 ** 20 :=
        (Fine * Fine) / 2 ** 12;
      Second : constant Integer_64 range -2 ** 21 .. 2 ** 21 :=
        Down (Square * Integer_64 (Chip.T3), 2 ** 14);
   begin
      return Centidegrees (Down ((First + Second) * 5 + 128, 2 ** 8));
   end Temperature;

end BME280;
