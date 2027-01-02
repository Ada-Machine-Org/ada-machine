--  SPDX-License-Identifier: Apache-2.0
--
--  SAMD51: chapters 14 (GCLK) and 15 (MCLK) of the data sheet DS60001507N

with SAMD_PAC.GCLK;
with SAMD_PAC.MCLK;

package body SAMD_HAL.Clocks
  with SPARK_Mode
is
   use SAMD_PAC;

   Source : constant GCLK.GEN_Field := GCLK.GEN_GCLK1;
   --  The runtime uses the generators 0 and 11

   Core_Channel : constant array (SERCOM_Number) of Natural range 0 .. 47 :=
     [0 => 7, 1 => 8, 2 => 23, 3 => 24, 4 => 34, 5 => 35];
   --  GCLK_SERCOMn_CORE: table 14-9. The package has no names for the
   --  channels.

   procedure Enable_Source is
   begin
      --  The DFLL has 48 MHz, and the runtime leaves it on
      GCLK.GENCTRL (1) :=
        (SRC => GCLK.SRC_DFLL, DIV => 1, GENEN => True, others => <>);
      for Poll in 1 .. Poll_Limit loop
         declare
            Busy : constant GCLK.SYNCBUSY_Register := GCLK.SYNCBUSY;
         begin
            exit when not Busy.GENCTRL1;
         end;
      end loop;
   end Enable_Source;

   procedure Enable_Registers (Number : SERCOM_Number) is
   begin
      case Number is
         when 0 =>
            MCLK.APBAMASK.SERCOM0 := True;

         when 1 =>
            MCLK.APBAMASK.SERCOM1 := True;

         when 2 =>
            MCLK.APBBMASK.SERCOM2 := True;

         when 3 =>
            MCLK.APBBMASK.SERCOM3 := True;

         when 4 =>
            MCLK.APBDMASK.SERCOM4 := True;

         when 5 =>
            MCLK.APBDMASK.SERCOM5 := True;
      end case;
   end Enable_Registers;

   procedure Enable_SERCOM (Number : SERCOM_Number) is
      Channel : constant Natural := Core_Channel (Number);
   begin
      Enable_Registers (Number);

      --  A channel must be off while its source changes: chapter 14.6.3.3
      GCLK.PCHCTRL (Channel).CHEN := False;
      for Poll in 1 .. Poll_Limit loop
         declare
            Now : constant GCLK.PCHCTRL_Register :=
              GCLK.PCHCTRL_Register (GCLK.PCHCTRL (Channel));
         begin
            exit when not Now.CHEN;
         end;
      end loop;
      GCLK.PCHCTRL (Channel) := (GEN => Source, CHEN => True, others => <>);
      for Poll in 1 .. Poll_Limit loop
         declare
            Now : constant GCLK.PCHCTRL_Register :=
              GCLK.PCHCTRL_Register (GCLK.PCHCTRL (Channel));
         begin
            exit when Now.CHEN;
         end;
      end loop;
   end Enable_SERCOM;

end SAMD_HAL.Clocks;
