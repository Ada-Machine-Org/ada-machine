--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Envy_Wiring -- what is connected to what on the AZ-Envy. This file is the
--  only one that says so.
--
--  The manufacturer's documents could not be read (December 2026). Each
--  entry is marked:
--    [reported]  independent projects for this board say so and agree
--    [module]    a property of the ESP-12F module, not of this board
--    [assumed]   nobody says; a value to start with
--  A board has confirmed all pins. Still open: address, resistors, warming.
with ESP8266; use ESP8266;
with MQ2;     use type MQ2.Ratio;
package Envy_Wiring
  with Pure, SPARK_Mode
is
   --  SHT30, with pull-up resistors on the board. Its address is 16#44#
   --  [reported], but 16#45# according to one of the projects; the program
   --  tries both.
   SDA_Pin : constant Pin_Id := GPIO4;         --  [reported]
   SCL_Pin : constant Pin_Id := GPIO5;         --  [reported]

   LED_Pin    : constant Pin_Id := GPIO2;      --  [module] on when Low
   --  FLASH: Low when pressed
   Button_Pin : constant Pin_Id := GPIO0;      --  [reported]

   --  UART0 is on GPIO1 (TX) and GPIO3 (RX), 3.3 V. The USB socket supplies
   --  power only [reported by one project]: the pins need an adapter.
   TX_Pin : constant Pin_Id := GPIO1;
   RX_Pin : constant Pin_Id := GPIO3;

   pragma Compile_Time_Error
     (SDA_Pin = SCL_Pin or else SDA_Pin = LED_Pin or else SDA_Pin = Button_Pin
      or else SDA_Pin = TX_Pin or else SDA_Pin = RX_Pin
      or else SCL_Pin = LED_Pin or else SCL_Pin = Button_Pin
      or else SCL_Pin = TX_Pin or else SCL_Pin = RX_Pin
      or else LED_Pin = Button_Pin
      or else LED_Pin = TX_Pin or else LED_Pin = RX_Pin
      or else Button_Pin = TX_Pin or else Button_Pin = RX_Pin,
      "two things on one pin");

   --  The MQ-2 is on the only analogue input [reported]. Its heater runs as
   --  long as there is power: no project found a pin that switches it.
   --
   --  Load resistor and divider are not known. These values [assumed] fit the
   --  chip: 5 V at the sensor's output give 1 V at the pin. The load resistor
   --  has no influence on the ratio once the sensor is calibrated, supply and
   --  divider have.
   Gas_Circuit : constant MQ2.Circuit :=
     (Supply     => 5_000,
      Load       => 5_000,
      Upper      => 40_000,
      Lower      => 10_000,
      Full_Scale => 1_000);                    --  data sheet of the ESP8266

   --  Data sheet: more than 24 hours. One of the projects ignores the sensor
   --  for a minute.
   Gas_Warm_Up : constant MQ2.Seconds := 60;

   --  Below half of the clean-air value the LED stays on. Where that is in
   --  ppm nobody knows, see MQ2.
   Gas_Noticed : constant MQ2.Ratio := MQ2.Clean_Air / 2;

   --  Not corrected here: one of the projects subtracts 6 degrees from the
   --  temperature because the MQ-2, half a watt or more, warms the SHT30
   --  beside it. The relative humidity is then too low as well.
end Envy_Wiring;
