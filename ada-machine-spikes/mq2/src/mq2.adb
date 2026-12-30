--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
package body MQ2
  with SPARK_Mode
is

   function Output_Voltage (Reading : Count;
                            Highest : Highest_Count;
                            Wiring  : Circuit) return Microvolts
   is
      At_Pin : constant Wide range 0 .. 24_000 * 1_000 :=
        Wide'Min (Wide (Reading) * Wide (Wiring.Full_Scale) * 1_000
                  / Wide (Highest), 24_000 * 1_000);
      Upper  : constant Wide range 0 .. 1_000_000 := Wide (Wiring.Upper);
      Lower  : constant Wide range 100 .. 1_000_000 := Wide (Wiring.Lower);
   begin
      return Wide'Min (At_Pin + At_Pin * Upper / Lower, Microvolts'Last);
   end Output_Voltage;

   function Sensor_Resistance (Reading : Count;
                               Highest : Highest_Count;
                               Wiring  : Circuit) return Known_Resistance
   is
      Supply : constant Microvolts := Wide (Wiring.Supply) * 1_000;
      Output : constant Microvolts :=
        Output_Voltage (Reading, Highest, Wiring);
      Load   : constant Wide range 100 .. 1_000_000 := Wide (Wiring.Load);
      Result : constant Wide := (Supply - Output) * Load / Output;
   begin
      return Known_Resistance
        (Wide'Max (1, Wide'Min (Result, Wide (Resistance'Last))));
   end Sensor_Resistance;

   --  Both in hundredths.
   Clean_Air_Cents : constant := 980;

   function Reference_From_Clean_Air (Rs : Known_Resistance)
     return Known_Resistance
   is (Known_Resistance'Max (1, Rs * 100 / Clean_Air_Cents));

   --  A count of hundredths, as a value with two decimals; divided by 100 it
   --  is what was counted. Both steps are exact. Not "fixed * Integer":
   --  Integer has 16 bits on AVR.
   type Count_Value is delta 0.01 range 0.00 .. 10_000.00 with Small => 0.01;

   function To_Ratio (Rs, R0 : Known_Resistance) return Ratio is
      Cents : constant Wide range 0 .. 10_000 :=
        Wide'Min ((Wide (Rs) * 100 + Wide (R0) / 2) / Wide (R0), 10_000);
   begin
      return Ratio (Count_Value (Cents) / 100);
   end To_Ratio;

end MQ2;
