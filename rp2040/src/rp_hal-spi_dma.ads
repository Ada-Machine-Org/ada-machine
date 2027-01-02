--  SPDX-License-Identifier: Apache-2.0
--
--  Transfers over SPI with two DMA channels: one fills the FIFO, the other one
--  empties it. Configure the controller with RP_HAL.SPI and both channels with
--  RP_HAL.DMA_Channel first. Transfer is that of RP_HAL.SPI, so HAL.SPI_Bus
--  takes it, too.

with HAL; use HAL;
with RP_HAL.DMA_Channel;
with RP_PAC.SPI;

generic
   with package U is new RP_PAC.SPI.Instance (<>);
   with package Sender is new RP_HAL.DMA_Channel (<>);
   with package Receiver is new RP_HAL.DMA_Channel (<>);
   --  Two different channels
package RP_HAL.SPI_DMA
  with SPARK_Mode
is
   pragma
     Compile_Time_Error
       (Sender.Number = Receiver.Number, "SPI needs two different channels");

   procedure Transfer
     (Data_Out : Storage_Array;
      Data_In  : out Storage_Array;
      Status   : out Bus_Status)
   with
     Pre =>
       Data_Out'Length in Transfer_Length
       and then Data_In'Length = Data_Out'Length;

end RP_HAL.SPI_DMA;
