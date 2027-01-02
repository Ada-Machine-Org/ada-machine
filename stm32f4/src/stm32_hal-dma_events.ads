--  SPDX-License-Identifier: Apache-2.0
--
--  Waits for the end of a DMA with an interrupt, so that other tasks can work.
--  Needs a runtime with tasks. One task at a time can wait.

with Ada.Interrupts;
with HAL;
with STM32_HAL.DMA_Stream;
with System;

generic
   with package Stream is new STM32_HAL.DMA_Stream (<>);
   Priority : System.Interrupt_Priority := System.Interrupt_Priority'First;
package STM32_HAL.DMA_Events
  with SPARK_Mode
is

   procedure Wait (Status : out HAL.Bus_Status);
   --  Until the transfer that was started With_Events is finished

private

   protected Signal
     with Interrupt_Priority => Priority
   is
      entry Wait (Status : out HAL.Bus_Status);
   private
      procedure Handle
      with Attach_Handler => Ada.Interrupts.Interrupt_ID (Stream.Interrupt);

      Finished : Boolean := False;
      Result   : HAL.Bus_Status := HAL.Ok;
   end Signal;

end STM32_HAL.DMA_Events;
