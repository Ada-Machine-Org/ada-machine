--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Envy_Board -- the AZ-Envy as this program sees it: two sensors, an LED, a
--  button and a serial port.
with ESP8266.Clock, ESP8266.UART0, ESP8266.ADC, ESP8266.Generic_Pin;
with Machine.Generic_Clock, Machine.UART.Generic_Port, Machine.Log;
with Machine.GPIO.Generic_Digital_Out, Machine.GPIO.Generic_Digital_In;
with Machine.Blocking.Delays, Machine.Blocking.Bitbang_I2C;
with Machine.Blocking.Log_Sink;
with SHT3x.Sensor, MQ2.Sensor;
with Envy_Wiring; use Envy_Wiring;

package Envy_Board
  with SPARK_Mode
is
   package Clock_Sig is new Machine.Generic_Clock
     (Ticks            => ESP8266.Clock.Ticks,
      Ticks_Per_Second => ESP8266.Clock.Ticks_Per_Second,
      Now              => ESP8266.Clock.Now);
   package Delays is new Machine.Blocking.Delays (Clock_Sig);

   package UART0_Sig is new Machine.UART.Generic_Port
     (Frame       => ESP8266.UART0.Frame,
      Is_Tx_Ready => ESP8266.UART0.Is_Tx_Ready,
      Put_Frame   => ESP8266.UART0.Put_Frame,
      Is_Rx_Ready => ESP8266.UART0.Is_Rx_Ready,
      Get_Frame   => ESP8266.UART0.Get_Frame);
   package Sink is new Machine.Blocking.Log_Sink (UART0_Sig);

   --  Temperature and humidity
   package SDA is new ESP8266.Generic_Pin (SDA_Pin);
   package SCL is new ESP8266.Generic_Pin (SCL_Pin);
   package SDA_Out is new Machine.GPIO.Generic_Digital_Out (SDA.Set);
   package SDA_In  is new Machine.GPIO.Generic_Digital_In  (SDA.Get);
   package SCL_Out is new Machine.GPIO.Generic_Digital_Out (SCL.Set);
   package SCL_In  is new Machine.GPIO.Generic_Digital_In  (SCL.Get);
   package I2C is new Machine.Blocking.Bitbang_I2C
     (SDA_Out, SDA_In, SCL_Out, SCL_In, Delays.As_Signature);
   package Climate is new SHT3x.Sensor (I2C.As_Blocking, Delays.As_Signature);

   --  Gas. Valid is False if the converter does not finish within 1 ms.
   procedure Read_ADC (Value : out ESP8266.ADC.Reading; Valid : out Boolean);
   package Gas is new MQ2.Sensor
     (Reading => ESP8266.ADC.Reading,
      Read    => Read_ADC,
      Clock   => Clock_Sig,
      Wiring  => Gas_Circuit,
      Warm_Up => Gas_Warm_Up);

   package LED    is new ESP8266.Generic_Pin (LED_Pin);
   package Button is new ESP8266.Generic_Pin (Button_Pin);

   --  Pins, clock, serial port (115200 baud) and converter.
   procedure Setup;

   procedure Set_LED (On : Boolean);
   function Is_Button_Pressed return Boolean
     with Volatile_Function;

   --  What goes out through Sink; tools/decode_log.py knows them.
   Ev_Temperature  : constant Machine.Log.Event_Id := 16#1010#;
   --  Arg: 1/100 degree, two's complement
   Ev_Humidity     : constant Machine.Log.Event_Id := 16#1011#;  --  1/100 %
   Ev_Climate_Fail : constant Machine.Log.Event_Id := 16#1012#;
   --  Arg: position in Climate.Device_Status, 256 * that of the bus status
   Ev_Gas_Ratio    : constant Machine.Log.Event_Id := 16#1013#;  --  1/100
   Ev_Gas_Fail     : constant Machine.Log.Event_Id := 16#1014#;
   --  Arg: position in Gas.Sensor_Status
   Ev_Gas_Warm_Up  : constant Machine.Log.Event_Id := 16#1015#;  --  s left
   Ev_Gas_Air      : constant Machine.Log.Event_Id := 16#1016#;
   --  calibrated; Arg: R0 in ohms
   Ev_ADC          : constant Machine.Log.Event_Id := 16#1017#;
   --  the reading itself
   Ev_Set_Up       : constant Machine.Log.Event_Id := 16#1018#;
   --  from Setup. Arg: 1 all but the converter is ready, 2 that too. Alone,
   --  because nobody has documented what the converter needs.

   --  Degrees, percent and ratios have two decimals; the log has the count.
   type Hundredths is range -4_500 .. 13_000;

   procedure Report (Level : Machine.Log.Level;
                     Event : Machine.Log.Event_Id;
                     Arg   : Machine.Log.Arg);
   procedure Report_Climate (Result : SHT3x.Measurement);
   procedure Report_Climate_Failure (Status : Climate.Device_Status);
end Envy_Board;
