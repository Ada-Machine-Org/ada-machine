--  SPDX-License-Identifier: Apache-2.0
--
--  The smallest demo: text over USART2, with nothing but the registers. It is
--  here to show that the tools, the packages and the runtime work together.
--
--  Registers: reference manual RM0090, chapters 7.3 (clocks), 8.4 (GPIO), 30
--  (USART). The transmitter is at PA2, as on the Nucleo boards.

with HAL;
with HAL.Text;
with STM32_PAC.GPIOA;
with STM32_PAC.RCC;
with STM32_PAC.USART;

procedure Hello is
   use type STM32_PAC.USART.TXE_Field;

   package U renames STM32_PAC.USART.USART2;

   Clock   : constant := 42_000_000;
   --  APB1: the runtime sets it to a quarter of the 168 MHz of the processor
   Baud    : constant := 115_200;
   Divider : constant := (Clock + Baud / 2) / Baud;
   --  In steps of 1/16, rounded: with oversampling by 16 the factors cancel
   Whole   : constant := Divider / 16;
   Part    : constant := Divider mod 16;

   procedure Start is
      use STM32_PAC;
      AHB1 : RCC.AHB1ENR_Register := RCC.AHB1ENR;
      APB1 : RCC.APB1ENR_Register := RCC.APB1ENR;
      Mode : GPIOA.MODER_Register;
      Pins : GPIOA.AFRL_Register;
   begin
      AHB1.GPIOAEN := RCC.Enabled;
      RCC.AHB1ENR := AHB1;
      APB1.USART2EN := RCC.Enabled;
      RCC.APB1ENR := APB1;
      --  The errata sheet: the clock needs two cycles; reading takes longer
      AHB1 := RCC.AHB1ENR;
      pragma Unreferenced (AHB1);

      Pins := GPIOA.AFRL;
      Pins.AFRL2 := GPIOA.AF7;
      GPIOA.AFRL := Pins;
      Mode := GPIOA.MODER;
      Mode.MODER2 := GPIOA.Alternate;
      GPIOA.MODER := Mode;

      U.BRR := (DIV_Mantissa => Whole, DIV_Fraction => Part);
      U.CR1 := (UE => USART.Enabled, TE => USART.Enabled, others => <>);
   end Start;

   procedure Write (Data : HAL.Storage_Array) is
   begin
      for Element of Data loop
         while U.SR.TXE /= STM32_PAC.USART.TxEmpty loop
            null;
         end loop;
         U.DR := (DR => STM32_PAC.Bits_9 (Element), others => <>);
      end loop;
   end Write;

   package Output is new HAL.Text (Write);

begin
   Start;
   Output.Put_Line ("hello from registers of USART2");
end Hello;
