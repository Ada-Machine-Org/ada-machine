--  SPDX-License-Identifier: Apache-2.0
--
--  GPIOB, for STM32_HAL.Pin:
--
--     package PB6 is new STM32_HAL.Pin (STM32_HAL.Port_B.Port, 6);
--
--  Registers: RM0090, chapter 8.4.

with STM32_HAL.Ports;
with STM32_PAC;
package STM32_HAL.Port_B
  with SPARK_Mode
is
   procedure Enable_Clock;

   procedure Read
     (Register : Ports.Port_Register; Value : out STM32_PAC.Bits_32)
   with Inline;

   procedure Write (Register : Ports.Port_Register; Value : STM32_PAC.Bits_32)
   with Inline, Pre => Register not in Ports.Input;

   package Port is new Ports.Port (Enable_Clock, Read, Write);

end STM32_HAL.Port_B;
