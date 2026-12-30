--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  ESP8266.GPIO -- §6.4's shape, as in RP2040.GPIO, plus open drain.
with ESP8266_PAC.GPIO, ESP8266_PAC.IO_MUX;

package ESP8266.GPIO
  with Preelaborate, SPARK_Mode
is
   --  Open_Drain: Set_Low pulls the line to ground, Set_High lets go of it.
   --  Is_High reads the line, whoever pulls it.
   type Direction is (Input, Output, Open_Drain);

   --  These pins have no pull-down. The pull-up is weak: too weak to replace
   --  the resistors of an I2C bus, except for a test at low speed.
   type Pull is (Floating, Pull_Up);

   --  Also gives the pad its GPIO function. A pin that becomes an output
   --  starts with the level last set, so set that first.
   --  Changes the pin's own registers alone, and those not atomically: do
   --  not call it for one pin from two sides at once.
   procedure Configure (Pin : Pin_Id; Dir : Direction; P : Pull := Floating)
     with Global => (In_Out => (ESP8266_PAC.GPIO.GPIO_ENABLE_W1TS,
                                ESP8266_PAC.GPIO.GPIO_ENABLE_W1TC,
                                ESP8266_PAC.GPIO.GPIO_PIN,
                                ESP8266_PAC.IO_MUX.Pads));

   procedure Set_High (Pin : Pin_Id)
     with Inline_Always,
          Global => (Output => ESP8266_PAC.GPIO.GPIO_OUT_W1TS);
   procedure Set_Low  (Pin : Pin_Id)
     with Inline_Always,
          Global => (Output => ESP8266_PAC.GPIO.GPIO_OUT_W1TC);
   function  Is_High  (Pin : Pin_Id) return Boolean
     with Inline_Always, Volatile_Function,
          Global => (Input => ESP8266_PAC.GPIO.GPIO_IN);
end ESP8266.GPIO;
