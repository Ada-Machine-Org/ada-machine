--  SPDX-License-Identifier: Apache-2.0
--
--  A SERCOM as UART with its interrupts and a queue for each direction, for
--  the profile light_tasking. Make the instance at library level, because it
--  has a protected object.
--
--  SAMD51: each SERCOM has four interrupts. The first three are for the bits 0
--  to 2 of INTFLAG, so N0 is DRE and N2 is RXC (table 10-1 and chapter 34.8.8
--  of the data sheet DS60001507N).

with Ada.Interrupts;
with HAL;
with HAL.Byte_Queue;
with SAMD_HAL.Serial;
with SAMD_HAL.SERCOM_Data;
with SAMD_PAC.SERCOM;
with System;

generic
   with package U is new SAMD_PAC.SERCOM.Instance (<>);
   Transmit_Pads     : SAMD_PAC.SERCOM.TXPO_Field := SAMD_PAC.SERCOM.TXPO_PAD0;
   Receive_Pad       : SAMD_PAC.SERCOM.RXPO_Field := SAMD_PAC.SERCOM.PAD1;
   Transmit_Capacity : HAL.Transfer_Length := 64;
   Receive_Capacity  : HAL.Transfer_Length := 64;
   Priority          : System.Interrupt_Priority :=
     System.Interrupt_Priority'First;
package SAMD_HAL.Serial_Interrupt
  with SPARK_Mode
is
   package Polled is new SAMD_HAL.Serial (U, Transmit_Pads, Receive_Pad);

   procedure Configure
     (Clock, Baud : HAL.Positive_Hertz; Status : out HAL.Bus_Status)
   with
     Pre  => Polled.Is_Possible (Clock, Baud),
     Post => Status in HAL.Ok | HAL.Timeout;
   --  Also for a new baud rate. Then the bytes that are still in the queues,
   --  and the one on the wire, are lost

   procedure Write (Data : HAL.Storage_Array);
   --  Waits only while the queue is full. Only one task at a time may call it.

   procedure Read (Item : out HAL.Storage_Element; Available : out Boolean);
   --  Does not wait. Bytes that came while the queue was full are lost.

private

   package Data_Register is new SAMD_HAL.SERCOM_Data (U);

   protected Port
     with Interrupt_Priority => Priority
   is
      procedure Start
        (Clock, Baud : HAL.Positive_Hertz; Status : out HAL.Bus_Status)
      with
        Pre  => Polled.Is_Possible (Clock, Baud),
        Post => Status in HAL.Ok | HAL.Timeout;

      entry Put (Item : HAL.Storage_Element);

      procedure Get (Item : out HAL.Storage_Element; Available : out Boolean);

   private
      procedure Handle;
      pragma
        Attach_Handler (Handle, Ada.Interrupts.Interrupt_ID (U.N0_Interrupt));
      pragma
        Attach_Handler (Handle, Ada.Interrupts.Interrupt_ID (U.N2_Interrupt));

      Transmit : HAL.Byte_Queue.Queue (Transmit_Capacity);
      Receive  : HAL.Byte_Queue.Queue (Receive_Capacity);
      Space    : Boolean := True;
      --  In Transmit
   end Port;

end SAMD_HAL.Serial_Interrupt;
