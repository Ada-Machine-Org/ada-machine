--  SPDX-License-Identifier: Apache-2.0
--
--  A UART without interrupts: 8 bits, no parity, one stop bit. For every AVR
--  with the baud rate in one register UBRRn, and each of its USARTs:
--
--     package Console is new AVR_HAL.Serial (AVR_PAC.USART.USART0);
--
--  Registers: data sheet of the ATmega328P (DS40002061A), chapter 20

with AVR_PAC.USART;
with HAL;

generic
   with package U is new AVR_PAC.USART.Instance (<>);
package AVR_HAL.Serial
  with SPARK_Mode
is
   use type HAL.Hertz;

   subtype Baud_Rate is HAL.Positive_Hertz range 1 .. Clock_Hertz'Last / 8;

   function Is_Possible
     (Clock : Clock_Hertz; Baud : Baud_Rate; Double_Speed : Boolean := False)
      return Boolean
   with Global => null;
   --  Whether the divider fits, and the baud rate is at most 2.5 % wrong. The
   --  data sheet recommends an error of 2 % (1.5 % with Double_Speed) or less
   --  for the receiver. 115_200 at 16 MHz has 2.1 %, and only with
   --  Double_Speed.

   procedure Configure
     (Clock : Clock_Hertz; Baud : Baud_Rate; Double_Speed : Boolean := False)
   with
     Pre    => Is_Possible (Clock, Baud, Double_Speed),
     Inline_Always => True;
   --  Switches receiver and transmitter on, which also takes their pins from
   --  the port. Double_Speed: the receiver takes 8 samples of a bit, not 16.
   --  With static parameters, the compiler calculates the divider.

   procedure Write (Item : HAL.Storage_Element);
   --  Waits until the USART takes the byte, but not until it is on the wire

   procedure Write (Data : HAL.Storage_Array);

   procedure Flush;
   --  Waits until all that was written is on the wire, for example before the
   --  processor sleeps. If an interrupt comes at a bad moment while Write runs,
   --  Flush can return one byte too early.

   procedure Read
     (Item : out HAL.Storage_Element; Found, Damaged : out Boolean);
   --  Does not wait. If not Found, no byte is there and Item is 0. Damaged:
   --  the byte has no stop bit, or bytes before it were lost, because nobody
   --  read them.

private

   function Steps (Double_Speed : Boolean) return HAL.Positive_Hertz
   is (if Double_Speed then 8 else 16)
   with Post => Steps'Result in 8 | 16;
   --  Clock cycles for a bit, with a divider of 1

   function Rounding
     (Clock : Clock_Hertz; Baud : Baud_Rate; Double_Speed : Boolean)
      return HAL.Positive_Hertz
   is (Clock + Steps (Double_Speed) / 2 * Baud);

   function Divider
     (Clock : Clock_Hertz; Baud : Baud_Rate; Double_Speed : Boolean)
      return HAL.Hertz
   is (Rounding (Clock, Baud, Double_Speed) / (Steps (Double_Speed) * Baud));
   --  The register gets one less

   function Error
     (Clock : Clock_Hertz; Baud : Baud_Rate; Double_Speed : Boolean)
      return HAL.Hertz
   is (abs (Rounding (Clock, Baud, Double_Speed)
            mod (Steps (Double_Speed) * Baud)
            - Steps (Double_Speed) / 2 * Baud));
   --  Clock - Steps * Baud * Divider, without its sign

   function Is_Possible
     (Clock : Clock_Hertz; Baud : Baud_Rate; Double_Speed : Boolean := False)
      return Boolean
   is (Divider (Clock, Baud, Double_Speed) in 1 .. 4_096
       and then Error (Clock, Baud, Double_Speed) <= Clock / 40);

end AVR_HAL.Serial;
