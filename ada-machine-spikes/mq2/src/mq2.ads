--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  MQ2 -- the MQ-2 gas sensor: a heated tin dioxide layer whose resistance
--  falls when there is combustible gas or smoke in the air.
--
--  THIS IS NO SAFETY DEVICE. It must not be what tells you about a gas leak
--  or a fire: use an approved detector.
--
--  Here: the types and the calculation; the sensor itself is MQ2.Sensor.
--  Sources: Hanwei, "MQ-2 Semiconductor Sensor for Combustible Gas"
--  (technical data and curves); Winsen's text for the same sensor.
--
--  The result is a ratio, Rs/R0: the sensor's resistance now, over its
--  resistance in 1000 ppm of hydrogen (that is how Hanwei defines R0). There
--  is no conversion to ppm on purpose. The curves in the data sheet are
--  logarithmic drawings of a typical sensor, one per gas; the sensor cannot
--  tell which gas it is, and temperature and humidity shift the ratio by tens
--  of percent. A number in ppm would look like a measurement.
package MQ2
  with Pure, SPARK_Mode
is
   --  The sensor is between the supply and the output, the load resistor
   --  between the output and ground:
   --
   --     Supply -- sensor (Rs) --+-- output -- Upper --+-- ADC
   --                             |                     |
   --                            Load                 Lower
   --                             |                     |
   --                            GND                   GND
   type Millivolts is range 0 .. 24_000;
   type Ohms       is range 0 .. 1_000_000;

   type Circuit is record
      Supply     : Millivolts range 1_000 .. 24_000 := 5_000;
      --  5 .. 47 kOhm in the data sheet, many modules have 1 kOhm. If the
      --  divider has not much more than that, use the value of both in
      --  parallel.
      Load       : Ohms range 100 .. 1_000_000 := 5_000;
      --  Upper = 0: no divider.
      Upper      : Ohms := 0;
      Lower      : Ohms range 100 .. 1_000_000 := 10_000;
      --  The voltage at the ADC's pin that gives the highest reading.
      Full_Scale : Millivolts range 100 .. 24_000 := 5_000;
   end record;

   --  10 megohms stands for everything above as well: 3 to 30 kOhm is what the
   --  data sheet promises in 1000 ppm of isobutane, and several times that in
   --  clean air.
   type Resistance is range 0 .. 10_000_000;
   subtype Known_Resistance is Resistance range 1 .. Resistance'Last;

   --  100.00 stands for everything above as well.
   type Ratio is delta 0.01 range 0.00 .. 100.00 with Small => 0.01;

   --  Rs/R0 in clean air, read off the curve in the data sheet: a line a
   --  little below 10, without a tolerance given.
   Clean_Air : constant Ratio := 9.8;

   type Seconds is range 0 .. 7 * 86_400;

   --  An ADC result as a fraction of the highest one.
   type Count is range 0 .. 65_535;
   subtype Highest_Count is Count range 1 .. Count'Last;

   --  True if there is a sensor resistance that belongs to the reading: not
   --  at 0, where the resistance could be anything, and not at the end of the
   --  ADC's range or at the supply voltage.
   function Is_Measurable (Reading : Count;
                           Highest : Highest_Count;
                           Wiring  : Circuit) return Boolean;

   function Sensor_Resistance (Reading : Count;
                               Highest : Highest_Count;
                               Wiring  : Circuit) return Known_Resistance
     with Pre => Is_Measurable (Reading, Highest, Wiring);

   --  R0 from the resistance in clean air.
   function Reference_From_Clean_Air (Rs : Known_Resistance)
     return Known_Resistance;

   function To_Ratio (Rs, R0 : Known_Resistance) return Ratio;

private

   type Wide is range -2**63 .. 2**63 - 1;

   --  The voltage across the load resistor.
   subtype Microvolts is Wide
     range 0 .. 24_000 * 1_000 * (1_000_000 + 100) / 100;

   function Output_Voltage (Reading : Count;
                            Highest : Highest_Count;
                            Wiring  : Circuit) return Microvolts;

   function Is_Measurable (Reading : Count;
                           Highest : Highest_Count;
                           Wiring  : Circuit) return Boolean
   is (Reading > 0
       and then Reading < Highest
       and then Output_Voltage (Reading, Highest, Wiring)
                  in 1 .. Wide (Wiring.Supply) * 1_000 - 1);
end MQ2;
