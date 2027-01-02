--  SPDX-License-Identifier: Apache-2.0
--
--  What must be at library level: the protected objects and the other task

--  SPARK wants these for protected objects
pragma Profile (Jorvik);
pragma Partition_Elaboration_Policy (Sequential);

with STM32_HAL.DMA_Events;
with STM32_HAL.DMA_Serial;
with STM32_HAL.DMA_Stream;
with STM32_PAC.DMA;
with STM32_PAC.USART;

package DMA_Events_Parts
  with SPARK_Mode
is
   package Stream is new STM32_HAL.DMA_Stream (STM32_PAC.DMA.DMA1, 6);
   package Events is new STM32_HAL.DMA_Events (Stream);
   package Sender is new
     STM32_HAL.DMA_Serial
       (STM32_PAC.USART.USART2,
        Stream,
        Channel     => 4,
        With_Events => True,
        Wait        => Events.Wait);

   protected Work is
      procedure Count;
      function Rounds return Natural;
   private
      N : Natural := 0;
   end Work;

   task Other
     with Priority => 1;

end DMA_Events_Parts;
