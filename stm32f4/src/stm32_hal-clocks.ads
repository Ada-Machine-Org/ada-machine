--  SPDX-License-Identifier: Apache-2.0
--
--  Switches on the clock of a peripheral. A peripheral without its clock
--  ignores what the program writes, and reads as 0.
--
--  Registers: RCC_AHB1ENR, RCC_APB1ENR, RCC_APB2ENR (RM0090, chapter 7.3).
--
--  The register packages do not say which bit belongs to an Instance. The
--  number of its interrupt is the only thing in an Instance that says which
--  peripheral it is, and STM32_PAC.Interrupts has the same numbers with names.
--  So the generic procedures compare these. The compiler knows the number, and
--  only the code for one peripheral remains.
--
--  Each procedure reads a register of the RCC, changes a bit and writes it.
--  Call them before the program has tasks or interrupts that do the same.

with STM32_HAL.SPI_Registers;
with STM32_PAC.DMA;
with STM32_PAC.I2C;
with STM32_PAC.USART;

package STM32_HAL.Clocks
  with SPARK_Mode
is

   generic
      with package U is new STM32_PAC.USART.Instance (<>);
   procedure Enable_USART
   with Inline;

   generic
      with package I is new STM32_PAC.I2C.Instance (<>);
   procedure Enable_I2C
   with Inline;

   generic
      with package S is new STM32_HAL.SPI_Registers.Instance (<>);
   procedure Enable_SPI
   with Inline;

   generic
      with package D is new STM32_PAC.DMA.Instance (<>);
   procedure Enable_DMA
   with Inline;

   type Port_Letter is (A, B, C, D, E, F, G, H);
   --  The STM32F407 also has the port I

   procedure Enable_GPIO (Port : Port_Letter)
   with Inline;

end STM32_HAL.Clocks;
