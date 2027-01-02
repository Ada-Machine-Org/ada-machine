--  SPDX-License-Identifier: Apache-2.0
--
--  Any channel of the DMA controller, without interrupts. Chapter 2.5.

with HAL;       use HAL;
with RP_PAC.DMA;

generic
   Number : Natural;
   --  0 .. 11 on an RP2040, 0 .. 15 on an RP2350. A program uses each channel
   --  only for one thing
package RP_HAL.DMA_Channel
  with SPARK_Mode
is
   subtype Request is RP_PAC.DMA.TREQ_SEL_Field;
   --  Who tells the channel when it may move the next element. The names are in
   --  rp_pac, as TREQ_SEL_UART0_TX

   procedure Configure;
   --  Releases the controller, with all its channels, from reset. Not for two
   --  tasks at the same time: see RP_HAL.Resets

   procedure Start
     (From, To  : RP_PAC.Bits_32;
      Length    : Transfer_Length;
      Step_From : Boolean;
      Step_To   : Boolean;
      Pace      : Request := RP_PAC.DMA.TREQ_SEL_PERMANENT);
   --  Starts to move bytes and returns. From and To are addresses. Without a
   --  step it is always the same address, as for the register of a peripheral.
   --
   --  The memory must stay as it is until the channel has finished, and nothing
   --  here can check that. So the procedures below and the drivers with DMA
   --  return only when it has.

   procedure Wait (Status : out Bus_Status);
   --  Until the channel has finished. Timeout if it does not move anything for
   --  Max_Polls looks; the channel is stopped then

   procedure Copy
     (From : Storage_Array; To : out Storage_Array; Status : out Bus_Status)
   with
     Pre =>
       From'Length in Transfer_Length and then To'Length = From'Length;

   procedure Send
     (From        : Storage_Array;
      To_Register : RP_PAC.Bits_32;
      Pace        : Request;
      Status      : out Bus_Status)
   with Pre => From'Length in Transfer_Length;
   --  Sends bytes to a peripheral

end RP_HAL.DMA_Channel;
