--  SPDX-License-Identifier: Apache-2.0
--
--  GNATprove only looks at instances of generic packages. So this has one of
--  each driver, with the second peripheral of each kind: the demos use the first
--  ones.

pragma SPARK_Mode;
pragma Partition_Elaboration_Policy (Sequential);
--  SPARK asks for this if there are protected objects

with RP_HAL.DMA_Channel;
with RP_HAL.I2C;
with RP_HAL.Serial;
with RP_HAL.Serial_DMA;
with RP_HAL.Serial_Interrupt;
with RP_HAL.SPI;
with RP_HAL.SPI_DMA;
with RP_PAC.I2C;
with RP_PAC.SPI;
with RP_PAC.UART;

package Driver_Instances is

   package Console is new RP_HAL.Serial (RP_PAC.UART.UART1);
   package Sensors is new RP_HAL.I2C (RP_PAC.I2C.I2C1);
   package Displays is new RP_HAL.SPI (RP_PAC.SPI.SPI1);

   package Channel_0 is new RP_HAL.DMA_Channel (0);
   package Channel_11 is new RP_HAL.DMA_Channel (11);
   package Fast_Console is new
     RP_HAL.Serial_DMA (RP_PAC.UART.UART1, Channel_0);
   package Fast_Displays is new
     RP_HAL.SPI_DMA (RP_PAC.SPI.SPI1, Channel_0, Channel_11);

   package Queued_Console is new
     RP_HAL.Serial_Interrupt (RP_PAC.UART.UART0, Capacity => 100);

end Driver_Instances;
