--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  atmega328p-gpio.ads -- §6.4's GPIO shape, for every pin of the chip: the
--  pin is a parameter. ATmega328P.Generic_Pin is the other form, with the
--  pin fixed at compile time.
--  Set_High and Set_Low read, change and write back the whole port: an
--  interrupt handler must not do so to another pin of the same port.
--  Global contracts added beyond the literal §6.4 excerpt (§6.6). They name
--  all three ports, because the pin is only known at the call.
with ATmega328P_PAC.Port_B, ATmega328P_PAC.Port_C, ATmega328P_PAC.Port_D;

package ATmega328P.GPIO
  with Preelaborate, SPARK_Mode
is
   package B renames ATmega328P_PAC.Port_B;
   package C renames ATmega328P_PAC.Port_C;
   package D renames ATmega328P_PAC.Port_D;

   subtype Pin_Id is ATmega328P.Pin_Id;
   type Direction is (Input, Output);

   procedure Configure (Pin : Pin_Id; Dir : Direction)
     with Global => (In_Out => (B.DDRB, C.DDRC, D.DDRD));
   procedure Set_High (Pin : Pin_Id)
     with Inline_Always, Global => (In_Out => (B.PORTB, C.PORTC, D.PORTD));
   procedure Set_Low  (Pin : Pin_Id)
     with Inline_Always, Global => (In_Out => (B.PORTB, C.PORTC, D.PORTD));
   function  Is_High  (Pin : Pin_Id) return Boolean
     with Inline_Always, Volatile_Function,
          Global => (Input => (B.PINB, C.PINC, D.PIND));
                    --  a function reading volatile (hardware) state may
                    --  return differently on identical-looking calls;
                    --  SPARK requires Volatile_Function to say so (RM
                    --  7.1.3(9)).
end ATmega328P.GPIO;
