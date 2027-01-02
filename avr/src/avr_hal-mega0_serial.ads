--  SPDX-License-Identifier: Apache-2.0
--
--  A UART without interrupts for the newer chips: megaAVR 0 as the ATmega4809,
--  and tinyAVR 0, 1 and 2. 8 bits, no parity, one stop bit. Their USART has
--  nothing in common with that of the others, so AVR_HAL.Serial is not for it.
--
--  The program must switch the pin TXD to output in the port.
--
--  Registers: family data sheet of the megaAVR 0 (DS40002015B), chapter 22

with AVR_PAC.USART;
with HAL;

generic
   with package U is new AVR_PAC.USART.Instance (<>);
package AVR_HAL.Mega0_Serial
  with SPARK_Mode
is
   use type HAL.Hertz;

   subtype Baud_Rate is HAL.Positive_Hertz range 1 .. Clock_Hertz'Last / 16;

   function Divider (Clock : Clock_Hertz; Baud : Baud_Rate) return HAL.Hertz
   is ((4 * Clock + Baud / 2) / Baud)
   with Global => null;
   --  64 * Clock / (16 * Baud), rounded. 6 bits are behind the point, so the
   --  error is less than 1 %.

   procedure Configure (Clock : Clock_Hertz; Baud : Baud_Rate)
   with Pre => Divider (Clock, Baud) in 64 .. 65_535, Inline_Always => True;

   procedure Write (Item : HAL.Storage_Element);
   --  Waits until the USART takes the byte, but not until it is on the wire

   procedure Write (Data : HAL.Storage_Array);

   procedure Read
     (Item : out HAL.Storage_Element; Found, Damaged : out Boolean);
   --  Does not wait. If not Found, no byte is there and Item is 0. Damaged:
   --  the byte has no stop bit, or bytes before it were lost, because nobody
   --  read them.

end AVR_HAL.Mega0_Serial;
