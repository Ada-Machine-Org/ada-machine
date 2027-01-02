--  SPDX-License-Identifier: Apache-2.0
--
--  A USART with 8 data bits, no parity and 1 stop bit, with an interrupt and a
--  queue for each direction. Needs a runtime with tasks.
--
--     package Console is
--       new STM32_HAL.Interrupt_Serial (STM32_PAC.USART.USART2);
--
--  The handler belongs to the interrupt of this USART: the number comes from
--  the Instance. Registers: RM0090, chapter 30.

with Ada.Interrupts;
with HAL;
with HAL.Byte_Queue;
with STM32_HAL.Serial;
with STM32_PAC.USART;
with System;

generic
   with package U is new STM32_PAC.USART.Instance (<>);
   Send_Capacity : HAL.Transfer_Length := 64;
   Receive_Capacity : HAL.Transfer_Length := 64;
   Priority : System.Interrupt_Priority := System.Interrupt_Priority'First;
package STM32_HAL.Interrupt_Serial
  with SPARK_Mode
is
   package Basic is new STM32_HAL.Serial (U);

   procedure Configure (Clock, Baud : HAL.Positive_Hertz)
   with Pre => Basic.Is_Possible (Clock, Baud);
   --  Also for a new baud rate. Then the bytes that are still in the queues,
   --  and the one on the wire, are lost

   procedure Write (Data : HAL.Storage_Array);
   --  Waits only while the queue is full. One task at a time

   procedure Read (Item : out HAL.Storage_Element; Success : out Boolean);
   --  The oldest received byte, if there is one. It does not wait

   procedure Wait_And_Read (Item : out HAL.Storage_Element);
   --  Waits for a byte. One task at a time

   procedure Take_Lost (Count : out Natural);
   --  How many times received bytes were lost since the last call: the queue
   --  was full, the handler came too late, or the byte was damaged: no stop
   --  bit, or noise

private

   protected Port
     with Interrupt_Priority => Priority
   is
      procedure Start (Clock, Baud : HAL.Positive_Hertz)
      with Pre => Basic.Is_Possible (Clock, Baud);
      entry Put (Item : HAL.Storage_Element);
      entry Wait_And_Get (Item : out HAL.Storage_Element);
      procedure Get (Item : out HAL.Storage_Element; Success : out Boolean);
      procedure Take_Lost (Count : out Natural);
   private
      procedure Handle
      with Attach_Handler => Ada.Interrupts.Interrupt_ID (U.Interrupt);

      To_Send  : HAL.Byte_Queue.Queue (Send_Capacity);
      Received : HAL.Byte_Queue.Queue (Receive_Capacity);
      Has_Room : Boolean := True;
      Has_Data : Boolean := False;
      --  Barriers can only be simple
      Lost     : Natural := 0;
   end Port;

end STM32_HAL.Interrupt_Serial;
