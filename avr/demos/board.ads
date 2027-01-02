--  SPDX-License-Identifier: Apache-2.0
--
--  What all demos have in common: an ATmega with a crystal of 16 MHz, as on an
--  Arduino Uno or Mega, and text on its first USART.

with AVR_HAL.Serial;
with AVR_PAC.USART;
with HAL.Text;

package Board
  with SPARK_Mode
is
   Clock : constant := 16_000_000;
   Baud  : constant := 38_400;

   package Console is new AVR_HAL.Serial (AVR_PAC.USART.USART0);
   package Output is new HAL.Text (Console.Write);
end Board;
