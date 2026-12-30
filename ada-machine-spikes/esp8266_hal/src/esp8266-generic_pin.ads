--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  ESP8266.Generic_Pin -- one pin, fixed at compile time, in the shape that
--  Machine.GPIO's signatures want. ESP8266.GPIO is the other form, with the
--  pin as a parameter.
with Machine.GPIO;
with ESP8266.GPIO;
with ESP8266_PAC.GPIO, ESP8266_PAC.IO_MUX;
generic
   Pin : Pin_Id;
package ESP8266.Generic_Pin
  with Preelaborate, SPARK_Mode
is
   package Registers renames ESP8266_PAC.GPIO;

   --  Starts with the level Initial. For an open-drain line, High means that
   --  the line is let go.
   procedure Configure_Output (Initial : Machine.GPIO.Level)
     with Global => (In_Out => (Registers.GPIO_OUT_W1TS,
                                Registers.GPIO_OUT_W1TC,
                                Registers.GPIO_ENABLE_W1TS,
                                Registers.GPIO_ENABLE_W1TC,
                                Registers.GPIO_PIN,
                                ESP8266_PAC.IO_MUX.Pads));
   procedure Configure_Open_Drain
     (Initial : Machine.GPIO.Level := Machine.GPIO.High;
      P       : GPIO.Pull          := GPIO.Floating)
     with Global => (In_Out => (Registers.GPIO_OUT_W1TS,
                                Registers.GPIO_OUT_W1TC,
                                Registers.GPIO_ENABLE_W1TS,
                                Registers.GPIO_ENABLE_W1TC,
                                Registers.GPIO_PIN,
                                ESP8266_PAC.IO_MUX.Pads));
   procedure Configure_Input (P : GPIO.Pull := GPIO.Floating)
     with Global => (In_Out => (Registers.GPIO_ENABLE_W1TS,
                                Registers.GPIO_ENABLE_W1TC,
                                Registers.GPIO_PIN,
                                ESP8266_PAC.IO_MUX.Pads));

   procedure Set (To : Machine.GPIO.Level)
     with Inline_Always,
          Global => (In_Out => (Registers.GPIO_OUT_W1TS,
                                Registers.GPIO_OUT_W1TC));
   function Get return Machine.GPIO.Level
     with Inline_Always, Volatile_Function,
          Global => (Input => Registers.GPIO_IN);
end ESP8266.Generic_Pin;
