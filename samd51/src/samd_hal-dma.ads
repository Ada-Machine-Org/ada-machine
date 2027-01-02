--  SPDX-License-Identifier: Apache-2.0
--
--  The DMA controller with any of its channels: it copies memory, or sends an
--  array to a register of a peripheral. Each call waits for the end, so no
--  array is in use by the DMA controller after a call, whatever its Status is.
--
--  Registers and descriptors: chapter 22 of the data sheet.

with HAL;
with SAMD_HAL.DMA_Channels;
with SAMD_PAC;

package SAMD_HAL.DMA
  with SPARK_Mode
is
   subtype Channel_Number is SAMD_HAL.DMA_Channels.Channel_Number;
   subtype Trigger_Source is SAMD_HAL.DMA_Channels.Trigger_Source;

   procedure Initialize;
   --  Call it once, before the other procedures

   procedure Copy
     (Channel : Channel_Number;
      From    : HAL.Storage_Array;
      To      : out HAL.Storage_Array;
      Status  : out HAL.Bus_Status)
   with
     Pre  =>
       From'Length in HAL.Transfer_Length and then To'Length = From'Length,
     Post => Status in HAL.Ok | HAL.Bus_Error | HAL.Timeout;
   --  If Status is not Ok, To means nothing

   procedure Send
     (Channel  : Channel_Number;
      From     : HAL.Storage_Array;
      Register : SAMD_PAC.Bits_32;
      Trigger  : Trigger_Source;
      Status   : out HAL.Bus_Status)
   with
     Pre  => From'Length in HAL.Transfer_Length,
     Post => Status in HAL.Ok | HAL.Bus_Error | HAL.Timeout;
   --  Register: the address of the register DATA of a peripheral. Trigger: its
   --  signal that it can take the next byte. At the end the last byte is in
   --  the register, but not yet on the wire.

end SAMD_HAL.DMA;
