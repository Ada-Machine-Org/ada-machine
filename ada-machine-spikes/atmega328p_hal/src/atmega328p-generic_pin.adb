--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with Interfaces; use Interfaces;

package body ATmega328P.Generic_Pin
  with SPARK_Mode
is
   use Machine.GPIO;

   function Port return Port_Id is (Port_Of (Pin));
   function Mask return Unsigned_8 is (Shift_Left (1, Natural (Bit_Of (Pin))));

   --  Is the pin's bit in Now other than it should be?
   function Differs (Now : Unsigned_8; Wanted : Level) return Boolean is
     (((Now and Mask) /= 0) /= (Wanted = High));

   procedure Set (To : Level) is
      Now : Unsigned_8;
   begin
      case Port is
         when Port_B =>
            Now := B.PORTB;
            if Differs (Now, To) then
               B.PINB := Mask;
            end if;
         when Port_C =>
            Now := C.PORTC;
            if Differs (Now, To) then
               C.PINC := Mask;
            end if;
         when Port_D =>
            Now := D.PORTD;
            if Differs (Now, To) then
               D.PIND := Mask;
            end if;
      end case;
   end Set;

   function Get return Level is
      Now : Unsigned_8;
   begin
      case Port is
         when Port_B => Now := B.PINB;
         when Port_C => Now := C.PINC;
         when Port_D => Now := D.PIND;
      end case;
      return (if (Now and Mask) /= 0 then High else Low);
   end Get;

   procedure Configure_Output (Initial : Level) is
      Now : Unsigned_8;
   begin
      Set (Initial);           --  the level first, so the pin starts with it
      case Port is
         when Port_B =>
            Now := B.DDRB;
            B.DDRB := Now or Mask;
         when Port_C =>
            Now := C.DDRC;
            C.DDRC := Now or Mask;
         when Port_D =>
            Now := D.DDRD;
            D.DDRD := Now or Mask;
      end case;
   end Configure_Output;

   procedure Configure_Input (Pull_Up : Boolean) is
      Now : Unsigned_8;
   begin
      case Port is
         when Port_B =>
            Now := B.DDRB;
            B.DDRB := Now and not Mask;
         when Port_C =>
            Now := C.DDRC;
            C.DDRC := Now and not Mask;
         when Port_D =>
            Now := D.DDRD;
            D.DDRD := Now and not Mask;
      end case;
      Set (if Pull_Up then High else Low);
   end Configure_Input;

end ATmega328P.Generic_Pin;
