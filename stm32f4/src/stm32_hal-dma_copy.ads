--  SPDX-License-Identifier: Apache-2.0
--
--  Copies memory with any stream of DMA2:
--
--     package Stream is new STM32_HAL.DMA_Stream (STM32_PAC.DMA.DMA2, 0);
--     procedure Copy is new STM32_HAL.DMA_Copy (Stream);
--
--  The first call switches on the clock of the DMA. RM0090, chapter 10.3.6
--  "Memory-to-memory mode".

with HAL;
with STM32_HAL.DMA_Stream;

generic
   with package Stream is new STM32_HAL.DMA_Stream (<>);
procedure STM32_HAL.DMA_Copy
  (Source : HAL.Storage_Array;
   Target : out HAL.Storage_Array;
   Status : out HAL.Bus_Status)
with
  SPARK_Mode,
  Pre =>
    Stream.Can_Copy
    and then Source'Length in HAL.Transfer_Length
    and then Target'Length = Source'Length;
--  Ends when all is copied. Status is Ok or Bus_Error
