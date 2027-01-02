--  SPDX-License-Identifier: Apache-2.0
--
--  SAMD21: chapters 15 (GCLK) and 16 (PM) of the data sheet DS40001882

with SAMD_PAC.GCLK;
with SAMD_PAC.PM;

package body SAMD_HAL.Clocks
  with SPARK_Mode
is
   use SAMD_PAC;
   use type GCLK.ID_Field;

   procedure Enable_Source is null;
   --  Generator 0 is the clock of the processor, and the runtime sets it to
   --  48 MHz

   procedure Enable_Registers (Number : SERCOM_Number) is
   begin
      case Number is
         when 0 =>
            PM.APBCMASK.SERCOM0 := True;

         when 1 =>
            PM.APBCMASK.SERCOM1 := True;

         when 2 =>
            PM.APBCMASK.SERCOM2 := True;

         when 3 =>
            PM.APBCMASK.SERCOM3 := True;

         when 4 =>
            PM.APBCMASK.SERCOM4 := True;

         when 5 =>
            PM.APBCMASK.SERCOM5 := True;
      end case;
   end Enable_Registers;

   procedure Enable_SERCOM (Number : SERCOM_Number) is
   begin
      Enable_Registers (Number);

      --  A channel must be off while its source changes: chapter 15.6.3.3. ID
      --  says which channel it is. To read its old GEN first, ID must be
      --  written with 8 bits, and the package has only the register of 16
      --  bits. So this writes GEN at the same time as CLKEN.
      GCLK.CLKCTRL :=
        (ID     => GCLK.ID_SERCOM0_CORE + GCLK.ID_Field (Number),
         GEN    => GCLK.GEN_GCLK0,
         others => <>);
      for Poll in 1 .. Poll_Limit loop
         declare
            Now : constant GCLK.CLKCTRL_Register := GCLK.CLKCTRL;
         begin
            exit when not Now.CLKEN;
         end;
      end loop;
      GCLK.CLKCTRL :=
        (ID     => GCLK.ID_SERCOM0_CORE + GCLK.ID_Field (Number),
         GEN    => GCLK.GEN_GCLK0,
         CLKEN  => True,
         others => <>);
      for Poll in 1 .. Poll_Limit loop
         declare
            State : constant GCLK.STATUS_Register := GCLK.STATUS;
         begin
            exit when not State.SYNCBUSY;
         end;
      end loop;
   end Enable_SERCOM;

end SAMD_HAL.Clocks;
