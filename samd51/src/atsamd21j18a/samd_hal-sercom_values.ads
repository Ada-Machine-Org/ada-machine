--  SPDX-License-Identifier: Apache-2.0
--
--  Values for the registers of a SERCOM that are of one type here, and of
--  another for the SAMD51. So the drivers take them from here.

with SAMD_PAC.SERCOM;

package SAMD_HAL.SERCOM_Values
  with SPARK_Mode
is
   use type SAMD_PAC.Bits_2;

   Data_0_Clock_1 : constant SAMD_PAC.SERCOM.DOPO_Field :=
     SAMD_PAC.SERCOM.PAD0;
   Data_3_Clock_1 : constant SAMD_PAC.SERCOM.DOPO_Field :=
     SAMD_PAC.SERCOM.PAD2;
   --  For an SPI controller: the pads for data out and for the clock

   Bus_Idle : constant SAMD_PAC.SERCOM.I2CM_STATUS_Register :=
     (BUSSTATE => 1, others => <>);

   function Is_Idle
     (Status : SAMD_PAC.SERCOM.I2CM_STATUS_Register) return Boolean
   is (Status.BUSSTATE = 1);

end SAMD_HAL.SERCOM_Values;
