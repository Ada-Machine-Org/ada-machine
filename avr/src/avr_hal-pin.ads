--  SPDX-License-Identifier: Apache-2.0
--
--  One pin of a port:
--
--     package LED is new AVR_HAL.Pin (AVR_PAC.PORT.PORTB, Number => 5);
--
--  On most ports the compiler makes one instruction of each of these. On the
--  ports H to L of the larger chips there is no such instruction: there, an
--  interrupt that changes another pin of the same port at the same time can
--  lose its change.
--
--  Registers: data sheet of the ATmega328P (DS40002061A), chapter 14

with AVR_PAC.PORT;

generic
   with package P is new AVR_PAC.PORT.Instance (<>);
   Number : Natural;
package AVR_HAL.Pin
  with SPARK_Mode
is
   pragma Compile_Time_Error (Number not in 0 .. 7, "a port has pins 0 to 7");

   procedure Make_Output
   with Inline_Always => True;

   procedure Make_Input
   with Inline_Always => True;
   --  Set_High then switches the pull-up resistor on, Set_Low off

   procedure Set_High
   with Inline_Always => True;

   procedure Set_Low
   with Inline_Always => True;

   procedure Toggle
   with Inline_Always => True;

   procedure Read (High : out Boolean)
   with Inline_Always => True;

end AVR_HAL.Pin;
