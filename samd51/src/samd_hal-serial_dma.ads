--  SPDX-License-Identifier: Apache-2.0
--
--  Sends with a UART and the DMA controller. Start the UART with
--  SAMD_HAL.Serial, and the controller with SAMD_HAL.DMA.Initialize.

with HAL;
with SAMD_HAL.DMA;
with SAMD_PAC.SERCOM;

generic
   with package U is new SAMD_PAC.SERCOM.Instance (<>);
   Channel : SAMD_HAL.DMA.Channel_Number;
   Trigger : SAMD_HAL.DMA.Trigger_Source;
   --  SAMD_HAL.DMA_Channels.SERCOM_Transmit has it. An instance of the package
   --  does not know its number.
package SAMD_HAL.Serial_DMA
  with SPARK_Mode
is
   procedure Write (Data : HAL.Storage_Array; Status : out HAL.Bus_Status)
   with
     Pre  => Data'Length in HAL.Transfer_Length,
     Post => Status in HAL.Ok | HAL.Bus_Error | HAL.Timeout;
   --  Not below 9_600 baud: SAMD_HAL.DMA waits at least 1.6 ms for each byte,
   --  and below this rate Status can be Timeout although all is right

end SAMD_HAL.Serial_DMA;
