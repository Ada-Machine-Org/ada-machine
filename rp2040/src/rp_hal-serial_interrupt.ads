--  SPDX-License-Identifier: Apache-2.0
--
--  A UART with its interrupt and a queue for each direction. Chapter 4.2. Needs
--  the profile light_tasking.

with Ada.Interrupts;
with HAL; use HAL;
with HAL.Byte_Queue;
with RP_HAL.Pins;
with RP_HAL.Serial;
with RP_PAC.UART;
with System;

generic
   with package U is new RP_PAC.UART.Instance (<>);
   Capacity : Transfer_Length := 64;
   --  Of each queue, in addition to the two FIFOs with 32 bytes
package RP_HAL.Serial_Interrupt
  with SPARK_Mode
is
   package Line is new RP_HAL.Serial (U);
   --  For the contracts. Do not use its Read and Write

   procedure Configure (Clock, Baud : Positive_Hertz)
   with Pre => Line.Is_Possible (Clock, Baud);
   --  As in RP_HAL.Serial, also for a new baud rate. Then the bytes that are
   --  still in the queues and FIFOs, and the one on the wire, are lost

   procedure Connect_Pins (TX, RX : Pins.Pin_Number)
   renames Line.Connect_Pins;

   procedure Write (Data : Storage_Array);
   --  The task waits while the queue is full

   procedure Read (Item : out Storage_Element; Available : out Boolean);
   --  Does not wait

   procedure Wait_Read (Item : out Storage_Element);
   --  The task waits for the next byte

   procedure Get_Lost (Count : out Natural);
   --  How many bytes came with an error, or when the queue was full. If the
   --  FIFO was full, this is one more, however many bytes were lost then

private
   use HAL.Byte_Queue;

   --  Here and not in the body: a generic body must not have a protected object
   --  with a handler (Ada Reference Manual, C.3.1)
   protected Port
     with Interrupt_Priority => System.Interrupt_Priority'Last
   is
      entry Put (Item : Storage_Element);
      entry Get (Item : out Storage_Element);
      procedure Try_Get (Item : out Storage_Element; Available : out Boolean);
      procedure Get_Lost (Count : out Natural);
      procedure Start (Clock, Baud : Positive_Hertz)
      with Pre => Line.Is_Possible (Clock, Baud);
   private
      procedure Handle
      with Attach_Handler => Ada.Interrupts.Interrupt_ID (U.Interrupt);

      procedure Fill_FIFO;

      Outgoing : Queue (Capacity);
      Incoming : Queue (Capacity);
      Has_Room : Boolean := True;
      --  In Outgoing
      Has_Data : Boolean := False;
      --  In Incoming
      Lost     : Natural := 0;
   end Port;

end RP_HAL.Serial_Interrupt;
