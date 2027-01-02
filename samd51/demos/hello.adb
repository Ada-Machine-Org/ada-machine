--  SPDX-License-Identifier: Apache-2.0
--
--  The smallest demo: text over SERCOM3, with nothing but the registers. It is
--  here to show that the tools, the packages and the runtime work together.
--
--  Registers: SAM D5x/E5x data sheet DS60001507, chapters 14 (GCLK), 15
--  (MCLK), 32 (PORT) and 34 (SERCOM USART). The transmitter is at PA22.

with HAL;
with HAL.Text;
with SAMD_PAC.GCLK;
with SAMD_PAC.MCLK;
with SAMD_PAC.PORT;
with SAMD_PAC.SERCOM;

procedure Hello is
   package S renames SAMD_PAC.SERCOM.SERCOM3;

   Clock : constant := 48_000_000;
   --  The DFLL, which the runtime leaves on; generator 1 takes it
   Baud  : constant := 115_200;
   Rate  : constant := 65_536 - 65_536 * 16 * Baud / Clock;

   Core_Channel : constant := 24;
   --  GCLK_SERCOM3_CORE: table 14-9 of the data sheet

   Pin : constant := 22;

   procedure Start is
      use SAMD_PAC;
      Bus : MCLK.APBBMASK_Register := MCLK.APBBMASK;
   begin
      Bus.SERCOM3 := True;
      MCLK.APBBMASK := Bus;
      GCLK.GENCTRL (1) :=
        (SRC => GCLK.SRC_DFLL, DIV => 1, GENEN => True, others => <>);
      GCLK.PCHCTRL (Core_Channel) :=
        (GEN => GCLK.GEN_GCLK1, CHEN => True, others => <>);

      --  Function C of an even pin
      PORT.GROUP0_PMUX (Pin / 2).PMUXE := PORT.PMUXE_C;
      PORT.GROUP0_PINCFG (Pin) := (PMUXEN => True, others => <>);

      S.USART_INT_CTRLA :=
        (MODE => SERCOM.MODE_USART_INT_CLK,
         RXPO => SERCOM.PAD1,
         TXPO => SERCOM.TXPO_PAD0,
         DORD => SERCOM.LSB,
         others => <>);
      S.USART_INT_BAUD := Rate;
      S.USART_INT_CTRLB := (TXEN => True, others => <>);
      while S.USART_INT_SYNCBUSY.CTRLB loop
         null;
      end loop;
      S.USART_INT_CTRLA :=
        (ENABLE => True,
         MODE   => SERCOM.MODE_USART_INT_CLK,
         RXPO   => SERCOM.PAD1,
         TXPO   => SERCOM.TXPO_PAD0,
         DORD   => SERCOM.LSB,
         others => <>);
      while S.USART_INT_SYNCBUSY.ENABLE loop
         null;
      end loop;
   end Start;

   procedure Write (Data : HAL.Storage_Array) is
   begin
      for Element of Data loop
         while not S.USART_INT_INTFLAG.DRE loop
            null;
         end loop;
         S.USART_INT_DATA := SAMD_PAC.Bits_32 (Element);
      end loop;
   end Write;

   package Output is new HAL.Text (Write);

begin
   Start;
   Output.Put_Line ("hello from registers of SERCOM3");
end Hello;
