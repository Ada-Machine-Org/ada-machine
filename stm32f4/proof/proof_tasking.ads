--  SPDX-License-Identifier: Apache-2.0
--
--  Instances of the drivers with interrupts, only for GNATprove

--  SPARK wants these for protected objects
pragma Profile (Jorvik);
pragma Partition_Elaboration_Policy (Sequential);

with STM32_HAL.DMA_Events;
with STM32_HAL.DMA_Serial;
with STM32_HAL.DMA_Stream;
with STM32_HAL.Interrupt_Serial;
with STM32_PAC.DMA;
with STM32_PAC.USART;

package Proof_Tasking
  with SPARK_Mode
is
   package Serial_1 is new STM32_HAL.Interrupt_Serial (STM32_PAC.USART.USART1);
   package Serial_3 is new STM32_HAL.Interrupt_Serial (STM32_PAC.USART.USART3);

   --  USART6 sends with stream 6 of DMA2, channel 5
   package Stream is new STM32_HAL.DMA_Stream (STM32_PAC.DMA.DMA2, 6);
   package Events is new STM32_HAL.DMA_Events (Stream);
   package Sender is new
     STM32_HAL.DMA_Serial
       (STM32_PAC.USART.USART6,
        Stream,
        Channel     => 5,
        With_Events => True,
        Wait        => Events.Wait);

end Proof_Tasking;
