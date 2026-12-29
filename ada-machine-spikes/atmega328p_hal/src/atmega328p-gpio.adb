--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with Interfaces; use Interfaces;

package body ATmega328P.GPIO
  with SPARK_Mode
is

   function Mask (Pin : Pin_Id) return Unsigned_8 is
     (Shift_Left (1, Natural (Bit_Of (Pin))));

   --  Now with the pin's bit set or cleared.
   function Changed (Now : Unsigned_8; Pin : Pin_Id; To : Boolean)
     return Unsigned_8
   is (if To then Now or Mask (Pin) else Now and not Mask (Pin));

   --  Every volatile read below is taken alone into a local constant first,
   --  then combined with other operators via that ordinary local -- SPARK
   --  requires a volatile read to be the whole right-hand side of an
   --  assignment/declaration, not combined with other operators in the same
   --  expression (SPARK RM 7.1.3(9)).

   procedure Configure (Pin : Pin_Id; Dir : Direction) is
   begin
      case Port_Of (Pin) is
         when Port_B =>
            declare
               Now : constant Unsigned_8 := B.DDRB;
            begin
               B.DDRB := Changed (Now, Pin, To => Dir = Output);
            end;
         when Port_C =>
            declare
               Now : constant Unsigned_8 := C.DDRC;
            begin
               C.DDRC := Changed (Now, Pin, To => Dir = Output);
            end;
         when Port_D =>
            declare
               Now : constant Unsigned_8 := D.DDRD;
            begin
               D.DDRD := Changed (Now, Pin, To => Dir = Output);
            end;
      end case;
   end Configure;

   procedure Set_High (Pin : Pin_Id) is
   begin
      case Port_Of (Pin) is
         when Port_B =>
            declare
               Now : constant Unsigned_8 := B.PORTB;
            begin
               B.PORTB := Changed (Now, Pin, To => True);
            end;
         when Port_C =>
            declare
               Now : constant Unsigned_8 := C.PORTC;
            begin
               C.PORTC := Changed (Now, Pin, To => True);
            end;
         when Port_D =>
            declare
               Now : constant Unsigned_8 := D.PORTD;
            begin
               D.PORTD := Changed (Now, Pin, To => True);
            end;
      end case;
   end Set_High;

   procedure Set_Low (Pin : Pin_Id) is
   begin
      case Port_Of (Pin) is
         when Port_B =>
            declare
               Now : constant Unsigned_8 := B.PORTB;
            begin
               B.PORTB := Changed (Now, Pin, To => False);
            end;
         when Port_C =>
            declare
               Now : constant Unsigned_8 := C.PORTC;
            begin
               C.PORTC := Changed (Now, Pin, To => False);
            end;
         when Port_D =>
            declare
               Now : constant Unsigned_8 := D.PORTD;
            begin
               D.PORTD := Changed (Now, Pin, To => False);
            end;
      end case;
   end Set_Low;

   function Is_High (Pin : Pin_Id) return Boolean is
      Now : Unsigned_8;
   begin
      case Port_Of (Pin) is
         when Port_B => Now := B.PINB;
         when Port_C => Now := C.PINC;
         when Port_D => Now := D.PIND;
      end case;
      return (Now and Mask (Pin)) /= 0;
   end Is_High;

end ATmega328P.GPIO;
