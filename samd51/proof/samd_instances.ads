--  SPDX-License-Identifier: Apache-2.0
--
--  The drivers for some SERCOMs: GNATprove analyzes instances of generic
--  packages, not the packages themselves

with SAMD_HAL.DMA_Channels;
with SAMD_HAL.I2C;
with SAMD_HAL.SERCOM_Values;
with SAMD_HAL.Serial;
with SAMD_HAL.Serial_DMA;
with SAMD_HAL.SPI;
with SAMD_PAC.SERCOM;

package SAMD_Instances
  with SPARK_Mode
is
   package Console is new SAMD_HAL.Serial (SAMD_PAC.SERCOM.SERCOM3);

   package Console_DMA is new
     SAMD_HAL.Serial_DMA
       (SAMD_PAC.SERCOM.SERCOM3,
        Channel => 5,
        Trigger => SAMD_HAL.DMA_Channels.SERCOM_Transmit (3));

   package Sensor_Bus is new SAMD_HAL.I2C (SAMD_PAC.SERCOM.SERCOM2);

   package Display_Bus is new
     SAMD_HAL.SPI
       (SAMD_PAC.SERCOM.SERCOM1,
        Output_Pads => SAMD_HAL.SERCOM_Values.Data_0_Clock_1,
        Input_Pad   => SAMD_PAC.SERCOM.PAD3);

end SAMD_Instances;
