--  SPDX-License-Identifier: Apache-2.0
--
--  Sends over a UART with a DMA channel. Configure the UART with RP_HAL.Serial
--  and the channel with RP_HAL.DMA_Channel first.

with HAL; use HAL;
with RP_HAL.DMA_Channel;
with RP_PAC.UART;

generic
   with package U is new RP_PAC.UART.Instance (<>);
   with package Channel is new RP_HAL.DMA_Channel (<>);
package RP_HAL.Serial_DMA
  with SPARK_Mode
is
   procedure Write (Data : Storage_Array; Status : out Bus_Status)
   with Pre => Data'Length in Transfer_Length;
   --  Returns when the last byte is in the FIFO of the UART. Not
   --  for less than 600 baud: there, one byte takes longer than the channel
   --  waits before it says Timeout

end RP_HAL.Serial_DMA;
