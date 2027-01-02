--  SPDX-License-Identifier: Apache-2.0
--
--  Instances of the drivers without interrupts, only for GNATprove

with STM32_HAL.Clocks;
with STM32_HAL.DMA_Serial;
with STM32_HAL.DMA_Stream;
with STM32_HAL.I2C_Controller;
with STM32_HAL.Pin;
with STM32_HAL.Port_A;
with STM32_HAL.Port_B;
with STM32_HAL.Port_C_To_H;
with STM32_HAL.Serial;
with STM32_HAL.SPI_Controller;
with STM32_HAL.SPI_Registers;
with STM32_PAC.DMA;
with STM32_PAC.GPIO;
with STM32_PAC.I2C;
with STM32_PAC.USART;

package Proof_Light
  with SPARK_Mode
is
   package C is new
     STM32_HAL.Port_C_To_H (STM32_PAC.GPIO.GPIOC, STM32_HAL.Clocks.C);
   package PA2 is new STM32_HAL.Pin (STM32_HAL.Port_A.Port, 2);
   package PB9 is new STM32_HAL.Pin (STM32_HAL.Port_B.Port, 9);
   package PC10 is new STM32_HAL.Pin (C.Port, 10);

   package Serial_1 is new STM32_HAL.Serial (STM32_PAC.USART.USART1);
   package Serial_2 is new STM32_HAL.Serial (STM32_PAC.USART.USART2);
   package Serial_3 is new STM32_HAL.Serial (STM32_PAC.USART.USART3);
   package Serial_6 is new STM32_HAL.Serial (STM32_PAC.USART.USART6);

   package I2C_1 is new STM32_HAL.I2C_Controller (STM32_PAC.I2C.I2C1);
   package I2C_2 is new STM32_HAL.I2C_Controller (STM32_PAC.I2C.I2C2);
   package I2C_3 is new STM32_HAL.I2C_Controller (STM32_PAC.I2C.I2C3);

   package SPI_1 is new
     STM32_HAL.SPI_Controller (STM32_HAL.SPI_Registers.SPI1);
   package SPI_2 is new
     STM32_HAL.SPI_Controller (STM32_HAL.SPI_Registers.SPI2);
   package SPI_3 is new
     STM32_HAL.SPI_Controller (STM32_HAL.SPI_Registers.SPI3);

   package Stream_10 is new STM32_HAL.DMA_Stream (STM32_PAC.DMA.DMA1, 0);
   package Stream_11 is new STM32_HAL.DMA_Stream (STM32_PAC.DMA.DMA1, 1);
   package Stream_12 is new STM32_HAL.DMA_Stream (STM32_PAC.DMA.DMA1, 2);
   package Stream_13 is new STM32_HAL.DMA_Stream (STM32_PAC.DMA.DMA1, 3);
   package Stream_24 is new STM32_HAL.DMA_Stream (STM32_PAC.DMA.DMA2, 4);
   package Stream_25 is new STM32_HAL.DMA_Stream (STM32_PAC.DMA.DMA2, 5);
   package Stream_26 is new STM32_HAL.DMA_Stream (STM32_PAC.DMA.DMA2, 6);
   package Stream_27 is new STM32_HAL.DMA_Stream (STM32_PAC.DMA.DMA2, 7);

   --  USART1 sends with stream 7 of DMA2, channel 4
   package Sender is new
     STM32_HAL.DMA_Serial
       (STM32_PAC.USART.USART1,
        Stream_27,
        Channel => 4,
        Wait    => Stream_27.Wait);

end Proof_Light;
