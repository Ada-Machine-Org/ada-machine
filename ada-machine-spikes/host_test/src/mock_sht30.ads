--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Mock_SHT30 -- an SHT30 on an open-drain I2C bus, down to the edges of the
--  two lines: a line is high only if master and sensor both let go of it.
--  For the checks of Machine.Blocking.Bitbang_I2C and of the driver above it.
--  Time passes only in Delay_Us and Delay_Ms.
--
--  Commands and times are written down here a second time, from the data
--  sheet and not from the driver.
with Machine;     use Machine;
with Machine.GPIO, Machine.I2C;

package Mock_SHT30
  with SPARK_Mode => Off
is
   Device_Address : constant Machine.I2C.Address_7_Bit := 16#44#;

   type Fault is
     (None,
      Absent,              --  no sensor, only the pull-ups
      Nack_On_Byte,        --  refuses the byte number Fault_At of a write
      Bad_Temperature_CRC,
      Bad_Humidity_CRC,
      Never_Ready,         --  measures for ever
      Hangs_Mid_Byte,      --  at power-up it is sending zeros: SDA is low
      SDA_Shorted,         --  low for ever
      SCL_Shorted,
      SCL_Held,            --  low for 50 ms, from the first acknowledge on
      SCL_Held_In_Answer,  --  the same, after the first byte of an answer
      Reset_Ignored);      --  keeps the heater on

   type Tally is range 0 .. 1_000_000;     --  of bytes, STARTs, ...
   subtype Byte_Number is Tally range 1 .. Tally'Last;

   --  A new bus and sensor, heater on, and running periodic measurements, as
   --  an earlier program may have left it.
   procedure Reset (Kind : Fault := None; Fault_At : Byte_Number := 1);

   type Word is mod 2**16;
   procedure Set_Air (Temperature, Humidity : Word);     --  raw values

   --  What happened on the bus since Reset.
   function Is_Bus_Free return Boolean;   --  lines high, last thing a STOP
   function Starts return Tally;          --  repeated ones included
   function Stops return Tally;
   function Bytes_Written return Tally;             --  acknowledged, without
   function Last_Written return Byte;               --  the address
   function Commands_Too_Early return Tally;        --  less than 1 ms after
   --  the one before, or during a measurement
   function Bytes_Sent return Tally;                --  by the sensor
   function Last_Command return Word;
   function Is_Heater_On return Boolean;
   function Elapsed_Us return Microseconds;
   function SCL_Low_Us return Microseconds;         --  held by the sensor

   procedure Set_SDA (To : Machine.GPIO.Level);
   procedure Set_SCL (To : Machine.GPIO.Level);
   function  Get_SDA return Machine.GPIO.Level;
   function  Get_SCL return Machine.GPIO.Level;
   procedure Delay_Us (Us : Microseconds);
   procedure Delay_Ms (Ms : Milliseconds);
end Mock_SHT30;
