--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
package body SHT3x
  with SPARK_Mode
is
   type Wide is range -2**31 .. 2**31 - 1;     --  Integer has 16 bits on AVR

   Full : constant := 65_535;

   --  A count of hundredths, as a value with two decimals; divided by 100 it
   --  is what was counted. Both steps are exact. Not "fixed * Integer", for
   --  the same reason as above.
   type Count_Value is delta 0.01 range -4_500.00 .. 13_000.00
     with Small => 0.01;

   function To_Celsius (Raw : Raw_Value) return Celsius is
      Cents : constant Wide range -4_500 .. 13_000 :=
        (Wide (Raw) * 17_500 + Full / 2) / Full - 4_500;
   begin
      return Celsius (Count_Value (Cents) / 100);
   end To_Celsius;

   function To_Percent_RH (Raw : Raw_Value) return Percent_RH is
      Cents : constant Wide range 0 .. 10_000 :=
        (Wide (Raw) * 10_000 + Full / 2) / Full;
   begin
      return Percent_RH (Count_Value (Cents) / 100);
   end To_Percent_RH;

   function To_Status (High, Low : Byte) return Status_Register is
     (Alert_Pending     => (High and 2#1000_0000#) /= 0,       --  bit 15
      Heater_On         => (High and 2#0010_0000#) /= 0,       --  13
      Humidity_Alert    => (High and 2#0000_1000#) /= 0,       --  11
      Temperature_Alert => (High and 2#0000_0100#) /= 0,       --  10
      Reset_Detected    => (Low  and 2#0001_0000#) /= 0,       --  4
      Command_Refused   => (Low  and 2#0000_0010#) /= 0,       --  1
      Checksum_Failed   => (Low  and 2#0000_0001#) /= 0);      --  0

   procedure Add (CRC : in out Byte; Data : Byte) is
   begin
      CRC := CRC xor Data;
      for Bit in 1 .. 8 loop
         CRC := (if CRC >= 16#80# then (CRC * 2) xor 16#31# else CRC * 2);
      end loop;
   end Add;

   function CRC_8 (High, Low : Byte) return Byte is
      CRC : Byte := 16#FF#;
   begin
      Add (CRC, High);
      Add (CRC, Low);
      return CRC;
   end CRC_8;

end SHT3x;
