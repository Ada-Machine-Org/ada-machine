--  SPDX-License-Identifier: Apache-2.0
--
with STM32_PAC.Interrupts;
with STM32_PAC.RCC;

package body STM32_HAL.Clocks
  with SPARK_Mode
is
   package RCC renames STM32_PAC.RCC;
   package Interrupts renames STM32_PAC.Interrupts;

   --  After the write, the clock needs two cycles of its bus to start (ES0182,
   --  "Delay after an RCC peripheral clock enabling"). Reading the register
   --  once more takes at least as long.

   ------------------
   -- Enable_USART --
   ------------------

   procedure Enable_USART is
      APB1 : RCC.APB1ENR_Register;
      APB2 : RCC.APB2ENR_Register;
   begin
      if U.Interrupt in Interrupts.USART1 | Interrupts.USART6 then
         APB2 := RCC.APB2ENR;
         if U.Interrupt = Interrupts.USART1 then
            APB2.USART1EN := RCC.Enabled;
         else
            APB2.USART6EN := RCC.Enabled;
         end if;
         RCC.APB2ENR := APB2;
         APB2 := RCC.APB2ENR;
      else
         APB1 := RCC.APB1ENR;
         if U.Interrupt = Interrupts.USART2 then
            APB1.USART2EN := RCC.Enabled;
         else
            pragma Assert (U.Interrupt = Interrupts.USART3);
            APB1.USART3EN := RCC.Enabled;
         end if;
         RCC.APB1ENR := APB1;
         APB1 := RCC.APB1ENR;
      end if;
      pragma Unreferenced (APB1, APB2);
   end Enable_USART;

   ----------------
   -- Enable_I2C --
   ----------------

   procedure Enable_I2C is
      APB1 : RCC.APB1ENR_Register := RCC.APB1ENR;
   begin
      if I.EV_Interrupt = Interrupts.I2C1_EV then
         APB1.I2C1EN := RCC.Enabled;
      elsif I.EV_Interrupt = Interrupts.I2C2_EV then
         APB1.I2C2EN := RCC.Enabled;
      else
         pragma Assert (I.EV_Interrupt = Interrupts.I2C3_EV);
         APB1.I2C3EN := RCC.Enabled;
      end if;
      RCC.APB1ENR := APB1;
      APB1 := RCC.APB1ENR;
      pragma Unreferenced (APB1);
   end Enable_I2C;

   ----------------
   -- Enable_SPI --
   ----------------

   procedure Enable_SPI is
      APB1 : RCC.APB1ENR_Register;
      APB2 : RCC.APB2ENR_Register;
   begin
      if S.Interrupt = Interrupts.SPI1 then
         APB2 := RCC.APB2ENR;
         APB2.SPI1EN := RCC.Enabled;
         RCC.APB2ENR := APB2;
         APB2 := RCC.APB2ENR;
      else
         APB1 := RCC.APB1ENR;
         if S.Interrupt = Interrupts.SPI2 then
            APB1.SPI2EN := RCC.Enabled;
         else
            --  SPI4 of the STM32F446 is missing: its bit is not there on the
            --  STM32F407, so the same text would not compile for both
            pragma Assert (S.Interrupt = Interrupts.SPI3);
            APB1.SPI3EN := RCC.Enabled;
         end if;
         RCC.APB1ENR := APB1;
         APB1 := RCC.APB1ENR;
      end if;
      pragma Unreferenced (APB1, APB2);
   end Enable_SPI;

   ----------------
   -- Enable_DMA --
   ----------------

   procedure Enable_DMA is
      AHB1 : RCC.AHB1ENR_Register := RCC.AHB1ENR;
   begin
      if D.Stream0_Interrupt = Interrupts.DMA1_Stream0 then
         AHB1.DMA1EN := RCC.Enabled;
      else
         pragma Assert (D.Stream0_Interrupt = Interrupts.DMA2_Stream0);
         AHB1.DMA2EN := RCC.Enabled;
      end if;
      RCC.AHB1ENR := AHB1;
      AHB1 := RCC.AHB1ENR;
      pragma Unreferenced (AHB1);
   end Enable_DMA;

   -----------------
   -- Enable_GPIO --
   -----------------

   procedure Enable_GPIO (Port : Port_Letter) is
      AHB1 : RCC.AHB1ENR_Register := RCC.AHB1ENR;
   begin
      case Port is
         when A => AHB1.GPIOAEN := RCC.Enabled;
         when B => AHB1.GPIOBEN := RCC.Enabled;
         when C => AHB1.GPIOCEN := RCC.Enabled;
         when D => AHB1.GPIODEN := RCC.Enabled;
         when E => AHB1.GPIOEEN := RCC.Enabled;
         when F => AHB1.GPIOFEN := RCC.Enabled;
         when G => AHB1.GPIOGEN := RCC.Enabled;
         when H => AHB1.GPIOHEN := RCC.Enabled;
      end case;
      RCC.AHB1ENR := AHB1;
      AHB1 := RCC.AHB1ENR;
      pragma Unreferenced (AHB1);
   end Enable_GPIO;

end STM32_HAL.Clocks;
