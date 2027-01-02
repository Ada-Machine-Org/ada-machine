--  SPDX-License-Identifier: Apache-2.0
--
--  A USART with 8 data bits, no parity and 1 stop bit, without interrupts:
--
--     package Console is new STM32_HAL.Serial (STM32_PAC.USART.USART2);
--
--  Registers: RM0090, chapter 30 "Universal synchronous asynchronous receiver
--  transmitter (USART)". The pins are not part of it: see STM32_HAL.Pin.
--
--  UART4 and UART5 have a package of their own, STM32_PAC.UART, with other
--  types, so this driver does not take them.

with HAL;
with STM32_PAC.USART;

generic
   with package U is new STM32_PAC.USART.Instance (<>);
package STM32_HAL.Serial
  with SPARK_Mode
is
   use type HAL.Hertz;

   function Divider (Clock, Baud : HAL.Positive_Hertz) return HAL.Hertz
   is (Clock / Baud
       + (if Clock mod Baud >= Baud - Clock mod Baud then 1 else 0))
   with Pre => Clock / Baud < 65_535;
   --  USARTDIV in steps of 1/16, rounded: with oversampling by 16, the factors
   --  16 cancel

   function Error (Clock, Baud : HAL.Positive_Hertz) return HAL.Hertz
   is (HAL.Hertz'Min (Clock mod Baud, Baud - Clock mod Baud));
   --  Of Divider * Baud, compared with Clock

   function Is_Possible (Clock, Baud : HAL.Positive_Hertz) return Boolean
   is (Clock / Baud in 16 .. 65_534
       and then Error (Clock, Baud) <= Clock / 40);
   --  The divider has 16 bits, a bit needs at least 16 cycles, and the baud
   --  rate is at most 2.5 % wrong. Only dividers below 20 can be worse

   procedure Configure (Clock, Baud : HAL.Positive_Hertz)
   with Pre => Is_Possible (Clock, Baud);
   --  Also switches on the clock of the USART. Clock is that of its bus: APB2
   --  for USART1 and USART6, APB1 for the others

   procedure Write (Item : HAL.Storage_Element);
   --  Waits until the register for sending is empty. This always happens after
   --  Configure, so there is no limit for the time

   procedure Write (Data : HAL.Storage_Array);

   procedure Flush;
   --  Waits until the last stop bit is on the wire. Call it only after
   --  Configure

   procedure Read (Item : out HAL.Storage_Element; Success : out Boolean);
   --  The next received byte, if there is one. It does not wait. If a byte was
   --  lost because nobody read it in time, nothing says so

end STM32_HAL.Serial;
