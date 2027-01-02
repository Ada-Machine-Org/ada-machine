--  SPDX-License-Identifier: Apache-2.0
--
--  GPIOC to GPIOH, for STM32_HAL.Pin:
--
--     package C is new STM32_HAL.Port_C_To_H (STM32_PAC.GPIO.GPIOC, Clocks.C);
--     package PC9 is new STM32_HAL.Pin (C.Port, 9);
--
--  The letter says which clock the port needs: nothing in an Instance of GPIO
--  does. A wrong one is not noticed.
--
--  Registers: RM0090, chapter 8.4.

with STM32_HAL.Clocks;
with STM32_HAL.Ports;
with STM32_PAC.GPIO;

generic
   with package P is new STM32_PAC.GPIO.Instance (<>);
   Letter : Clocks.Port_Letter;
package STM32_HAL.Port_C_To_H
  with SPARK_Mode
is
   procedure Enable_Clock;

   procedure Read
     (Register : Ports.Port_Register; Value : out STM32_PAC.Bits_32)
   with Inline;

   procedure Write (Register : Ports.Port_Register; Value : STM32_PAC.Bits_32)
   with Inline, Pre => Register not in Ports.Input;

   package Port is new Ports.Port (Enable_Clock, Read, Write);

end STM32_HAL.Port_C_To_H;
