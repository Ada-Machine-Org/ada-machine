--  SPDX-License-Identifier: Apache-2.0
--
--  A UART with interrupts and a buffer for each direction: 8 bits, no parity,
--  one stop bit. The instance must be a library-level package, and the runtime
--  one with tasks, because the interrupts call a protected object.
--
--  One handler is for both interrupts. With one for each, GNATprove would see
--  two tasks that use UDR, and say that this is a data race.
--
--  Registers: data sheet of the ATmega2560 (DS40002211), chapter 22

with AVR_HAL.Serial;
with AVR_PAC.USART;
with HAL;
with HAL.Byte_Queue;
private with Ada.Interrupts;
private with System;

generic
   with package U is new AVR_PAC.USART.Instance (<>);
   Transmit_Capacity : HAL.Transfer_Length := 32;
   Receive_Capacity : HAL.Transfer_Length := 32;
package AVR_HAL.Buffered_Serial
  with SPARK_Mode
is
   use type HAL.Storage_Offset;

   package Plain is new AVR_HAL.Serial (U);
   --  For Is_Possible and the types. Its Read and Write would disturb this
   --  driver.

   procedure Configure
     (Clock        : Clock_Hertz;
      Baud         : Plain.Baud_Rate;
      Double_Speed : Boolean := False)
   with Pre => Plain.Is_Possible (Clock, Baud, Double_Speed);
   --  Also for a new baud rate. Then the bytes that are still in the buffers,
   --  and the one on the wire, are lost

   procedure Write (Item : HAL.Storage_Element);
   --  The task waits if the buffer is full

   procedure Write (Data : HAL.Storage_Array);

   procedure Read (Item : out HAL.Storage_Element; Found : out Boolean);
   --  Does not wait. If not Found, Item is 0.

   procedure Wait_For (Item : out HAL.Storage_Element);
   --  The task waits for a byte. Only one task may do so.

   procedure Take_Lost (Lost : out Boolean);
   --  Whether bytes were lost or damaged since the last call

private

   protected Buffers
     with Interrupt_Priority => System.Interrupt_Priority'Last
   is
      procedure Start
        (Clock        : Clock_Hertz;
         Baud         : Plain.Baud_Rate;
         Double_Speed : Boolean)
      with Pre => Plain.Is_Possible (Clock, Baud, Double_Speed);

      entry Put (Item : HAL.Storage_Element);

      entry Wait_For (Item : out HAL.Storage_Element);

      procedure Get (Item : out HAL.Storage_Element; Found : out Boolean);

      procedure Take_Lost (Lost : out Boolean);

   private
      procedure Handle;
      pragma
        Attach_Handler (Handle, Ada.Interrupts.Interrupt_ID (U.RX_Interrupt));
      pragma
        Attach_Handler
          (Handle, Ada.Interrupts.Interrupt_ID (U.UDRE_Interrupt));

      Outgoing    : HAL.Byte_Queue.Queue (Transmit_Capacity);
      Incoming    : HAL.Byte_Queue.Queue (Receive_Capacity);
      Has_Room    : Boolean := True;
      --  In Outgoing: full, and after that, not yet half empty
      Has_Data    : Boolean := False;
      --  In Incoming
      Data_Lost   : Boolean := False;
   end Buffers;

end AVR_HAL.Buffered_Serial;
