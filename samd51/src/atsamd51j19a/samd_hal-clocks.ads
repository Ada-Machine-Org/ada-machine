--  SPDX-License-Identifier: Apache-2.0
--
--  The clocks of a SERCOM. A SERCOM needs two: one for its registers, and one
--  for the bus, which is the Clock for the procedures Configure.
--
--  Number is that of the SERCOM: 3 for SAMD_PAC.SERCOM.SERCOM3. Nothing checks
--  that it is the right one: an instance of the package does not know its
--  number.

with HAL;

package SAMD_HAL.Clocks
  with SPARK_Mode
is
   type SERCOM_Number is range 0 .. 5;

   SERCOM_Clock : constant HAL.Positive_Hertz := 48_000_000;

   procedure Enable_Source;
   --  Call it once, before Enable_SERCOM

   procedure Enable_Registers (Number : SERCOM_Number);
   --  Only the clock for the registers

   procedure Enable_SERCOM (Number : SERCOM_Number);
   --  Both clocks. If one does not start, Configure of the SERCOM returns
   --  Timeout.

end SAMD_HAL.Clocks;
