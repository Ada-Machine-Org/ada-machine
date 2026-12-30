--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Non-shipped conformance unit (§6.1): instantiates every relevant
--  Machine signature against ESP8266's own packages. If this compiles,
--  the crate conforms.
with Machine.Generic_Clock;
with Machine.UART.Generic_Port;
with Machine.RNG.Generic_Source;
with Machine.GPIO.Generic_Digital_Out, Machine.GPIO.Generic_Digital_In;
with Interfaces;
with ESP8266.Clock, ESP8266.UART0, ESP8266.RNG, ESP8266.Generic_Pin;
with ESP8266.GPIO16, ESP8266.ADC;
with ESP8266_PAC.RTC_GPIO;

package Conformance
  with SPARK_Mode
is

   package Clock_Check is new Machine.Generic_Clock
     (Ticks            => ESP8266.Clock.Ticks,
      Ticks_Per_Second => ESP8266.Clock.Ticks_Per_Second,
      Now              => ESP8266.Clock.Now);

   package UART0_Check is new Machine.UART.Generic_Port
     (Frame       => ESP8266.UART0.Frame,
      Is_Tx_Ready => ESP8266.UART0.Is_Tx_Ready,
      Put_Frame   => ESP8266.UART0.Put_Frame,
      Is_Rx_Ready => ESP8266.UART0.Is_Rx_Ready,
      Get_Frame   => ESP8266.UART0.Get_Frame);

   package RNG_Check is new Machine.RNG.Generic_Source
     (Word     => Interfaces.Unsigned_32,
      Is_Ready => ESP8266.RNG.Is_Ready,
      Get_Word => ESP8266.RNG.Get_Word);

   package GPIO14 is new ESP8266.Generic_Pin (ESP8266.GPIO14);
   package GPIO14_Out is new Machine.GPIO.Generic_Digital_Out (GPIO14.Set);
   package GPIO14_In  is new Machine.GPIO.Generic_Digital_In  (GPIO14.Get);

   procedure GPIO16_Set (To : Machine.GPIO.Level)
     with Global => (In_Out => ESP8266_PAC.RTC_GPIO.RTC_GPIO_OUT);
   function GPIO16_Get return Machine.GPIO.Level
     with Volatile_Function,
          Global => (Input => ESP8266_PAC.RTC_GPIO.RTC_GPIO_IN_DATA);
   package GPIO16_Out is new Machine.GPIO.Generic_Digital_Out (GPIO16_Set);
   package GPIO16_In  is new Machine.GPIO.Generic_Digital_In  (GPIO16_Get);

   --  No signature for an ADC; the unit is here so that it is analysed.
   subtype ADC_Reading is ESP8266.ADC.Reading;

end Conformance;
