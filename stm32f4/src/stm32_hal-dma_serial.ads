--  SPDX-License-Identifier: Apache-2.0
--
--  Sends with a USART and a DMA. The USART has been configured with
--  STM32_HAL.Serial. Without an interrupt:
--
--     package Stream is new STM32_HAL.DMA_Stream (STM32_PAC.DMA.DMA1, 6);
--     package Sender is
--       new STM32_HAL.DMA_Serial
--         (STM32_PAC.USART.USART2, Stream, Channel => 4, Wait => Stream.Wait);
--
--  With an interrupt, Wait is that of STM32_HAL.DMA_Events, and With_Events is
--  True.
--
--  Which stream and which channel belong to the USART is in RM0090, tables 42
--  and 43. Nothing in the register packages knows it, and a wrong one is not
--  noticed: then Write waits for ever.
--
--  Registers: RM0090, chapter 30.3.13 "Continuous communication using DMA".

with HAL;
with STM32_HAL.DMA_Stream;
with STM32_PAC.USART;

generic
   with package U is new STM32_PAC.USART.Instance (<>);
   with package Stream is new STM32_HAL.DMA_Stream (<>);
   Channel : Channel_Number;
   With_Events : Boolean := False;
   with procedure Wait (Status : out HAL.Bus_Status);
package STM32_HAL.DMA_Serial
  with SPARK_Mode
is

   procedure Configure;
   --  After the one of STM32_HAL.Serial, which ends the use of the DMA

   procedure Write (Data : HAL.Storage_Array; Status : out HAL.Bus_Status)
   with Pre => Data'Length in HAL.Transfer_Length;
   --  Ends when the last stop bit is on the wire. It first waits for the bytes
   --  that are still on their way, as after a Write of STM32_HAL.Serial. Only
   --  after a Write with another Status than Ok it does not

end STM32_HAL.DMA_Serial;
