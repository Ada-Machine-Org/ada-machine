--  SPDX-License-Identifier: Apache-2.0
--
--  Values for the registers of a SERCOM that are of one type here, and of
--  another for the SAMD21. So the drivers take them from here.

with SAMD_PAC.SERCOM;

package SAMD_HAL.SERCOM_Values
  with SPARK_Mode
is
   use type SAMD_PAC.SERCOM.BUSSTATE_Field;

   Data_0_Clock_1 : constant SAMD_PAC.SERCOM.DOPO_Field :=
     SAMD_PAC.SERCOM.DOPO_PAD0;
   Data_3_Clock_1 : constant SAMD_PAC.SERCOM.DOPO_Field :=
     SAMD_PAC.SERCOM.DOPO_PAD2;
   --  For an SPI controller: the pads for data out and for the clock

   Bus_Idle : constant SAMD_PAC.SERCOM.I2CM_STATUS_Register :=
     (BUSSTATE => SAMD_PAC.SERCOM.IDLE, others => <>);

   function Is_Idle
     (Status : SAMD_PAC.SERCOM.I2CM_STATUS_Register) return Boolean
   is (Status.BUSSTATE = SAMD_PAC.SERCOM.IDLE);

end SAMD_HAL.SERCOM_Values;
