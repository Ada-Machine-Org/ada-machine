--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  ATmega328P.Generic_Pin -- one pin, on any port, fixed at compile time.
--  ATmega328P.GPIO is the other form, with the pin as a parameter.
--
--  Set is safe when an interrupt handler drives other pins of the same
--  port: it changes a pin by writing 1 to its bit of PINx, which toggles
--  that bit alone in hardware, and not by reading, changing and writing back
--  the whole port. One pin must still belong to one side only.
--  Configure_* do write whole registers: call them before interrupts are on.
--
--  The Global contracts name all three ports: they are the same for every
--  instance, whichever port its pin is on.
with Machine.GPIO;
with ATmega328P_PAC.Port_B, ATmega328P_PAC.Port_C, ATmega328P_PAC.Port_D;
generic
   Pin : Pin_Id;
package ATmega328P.Generic_Pin
  with Preelaborate, SPARK_Mode
is
   package B renames ATmega328P_PAC.Port_B;
   package C renames ATmega328P_PAC.Port_C;
   package D renames ATmega328P_PAC.Port_D;

   procedure Configure_Output (Initial : Machine.GPIO.Level)
     with Global => (Input  => (B.PORTB, C.PORTC, D.PORTD),
                     In_Out => (B.PINB, C.PINC, D.PIND,
                                B.DDRB, C.DDRC, D.DDRD));
   procedure Configure_Input (Pull_Up : Boolean)
     with Global => (Input  => (B.PORTB, C.PORTC, D.PORTD),
                     In_Out => (B.PINB, C.PINC, D.PIND,
                                B.DDRB, C.DDRC, D.DDRD));

   procedure Set (To : Machine.GPIO.Level)
     with Inline_Always,
          Global => (Input  => (B.PORTB, C.PORTC, D.PORTD),
                     In_Out => (B.PINB, C.PINC, D.PIND));
   function Get return Machine.GPIO.Level
     with Inline_Always, Volatile_Function,
          Global => (Input => (B.PINB, C.PINC, D.PIND));
end ATmega328P.Generic_Pin;
