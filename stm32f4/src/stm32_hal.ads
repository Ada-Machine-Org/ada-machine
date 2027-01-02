--  SPDX-License-Identifier: Apache-2.0
--
--  Small drivers for the STM32F407 and the STM32F446, written from their
--  reference manuals: RM0090 and RM0390 of ST. They are a test of the register
--  packages STM32_PAC, not a product.

package STM32_HAL
  with SPARK_Mode, Pure
is

   Default_Polls : constant := 1_000_000;
   --  How often a driver looks at a flag before it gives up. Each look needs
   --  at least ten cycles, so this is more than 50 ms at 180 MHz. One byte
   --  needs less than 1 ms on an I2C bus with 10 kHz

   type Pin_Number is range 0 .. 15;

   type Function_Number is range 0 .. 15;
   --  AF0 to AF15 in the data sheet

   type Stream_Number is range 0 .. 7;
   type Channel_Number is range 0 .. 7;
   --  Of a DMA controller: a stream moves data, and its channel says which of
   --  eight peripherals asks for them

end STM32_HAL;
