--  SPDX-License-Identifier: Apache-2.0
--
--  One of the 16 streams of the two DMA controllers, for bytes:
--
--     package Sender is
--       new STM32_HAL.DMA_Stream (STM32_PAC.DMA.DMA1, Number => 6);
--
--  This package knows only numbers as addresses, so it is in SPARK.
--  STM32_HAL.DMA_Copy and STM32_HAL.DMA_Serial make them from arrays.
--
--  Registers and sequences: RM0090, chapter 10 "DMA controller", above all
--  10.3.17 "Stream configuration procedure". Which channel and which stream
--  belong to a peripheral is in its tables 42 and 43 (RM0390: 28 and 29).
--
--  A DMA does not reach the core-coupled memory of the STM32F407 at
--  16#1000_0000#.

with HAL;
with STM32_PAC.DMA;
with STM32_PAC.Interrupts;
with System.Storage_Elements;

generic
   with package D is new STM32_PAC.DMA.Instance (<>);
   Number : Stream_Number;
package STM32_HAL.DMA_Stream
  with SPARK_Mode
is
   subtype Integer_Address is System.Storage_Elements.Integer_Address;

   Can_Copy : constant Boolean :=
     D.Stream0_Interrupt = STM32_PAC.Interrupts.DMA2_Stream0;
   --  Only DMA2 can copy from memory to memory

   Interrupt : constant Integer :=
     (case Number is
        when 0 => D.Stream0_Interrupt,
        when 1 => D.Stream1_Interrupt,
        when 2 => D.Stream2_Interrupt,
        when 3 => D.Stream3_Interrupt,
        when 4 => D.Stream4_Interrupt,
        when 5 => D.Stream5_Interrupt,
        when 6 => D.Stream6_Interrupt,
        when 7 => D.Stream7_Interrupt);

   procedure Enable_Clock;
   --  Once, before the others

   procedure Start_Copy
     (Source, Target : Integer_Address; Length : HAL.Transfer_Length)
   with Pre => Can_Copy;

   procedure Start_Sending
     (Channel     : Channel_Number;
      Source      : Integer_Address;
      Register    : Integer_Address;
      Length      : HAL.Transfer_Length;
      With_Events : Boolean := False);
   --  From memory to the register of a peripheral, which asks for each byte.
   --  With_Events: with an interrupt at the end. Then the handler calls Look
   --  and Clear_Flags, and nobody else does: see STM32_HAL.DMA_Events

   procedure Look (Finished : out Boolean; Status : out HAL.Bus_Status);
   --  Status is Bus_Error if the DMA got one: then the transfer is finished,
   --  too

   procedure Wait (Status : out HAL.Bus_Status);
   --  Until the transfer is finished, without an interrupt. How long this
   --  takes depends on the peripheral, so there is no limit

   procedure Clear_Flags;
   --  Of this stream only. An interrupt needs it, the next Start_* does it
   --  itself

   procedure Stop;
   --  Afterwards the stream does not use the memory any more

end STM32_HAL.DMA_Stream;
