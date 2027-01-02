--  SPDX-License-Identifier: Apache-2.0
--
--  Copies memory with three of the channels, and sends over UART0 with one.

with Ada.Text_IO;
with Board;
with HAL; use HAL;
with RP_HAL.DMA_Channel;
with RP_HAL.Serial_DMA;
with RP_PAC.UART;

procedure Demo_DMA
  with SPARK_Mode
is
   use type Storage_Array;
   use type Storage_Element;
   use type Storage_Offset;

   generic
      with package Channel is new RP_HAL.DMA_Channel (<>);
   procedure Check (Name : String; Length : Transfer_Length)
   with Pre => Length <= 200;

   procedure Check (Name : String; Length : Transfer_Length) is
      --  One more byte on each side, which must stay as it is
      Source : Storage_Array (1 .. 200);
      Target : Storage_Array (0 .. 201) := [others => 16#EE#];
      Status : Bus_Status;
   begin
      for I in Source'Range loop
         Source (I) := Storage_Element (I * 5 mod 251);
      end loop;
      Channel.Configure;
      Channel.Copy (Source (1 .. Length), Target (1 .. Length), Status);
      Board.Report
        (Name,
         Status = Ok
         and then Target (1 .. Length) = Source (1 .. Length)
         and then Target (0) = 16#EE#
         and then Target (Length + 1) = 16#EE#);
   end Check;

   package First is new RP_HAL.DMA_Channel (0);
   package Middle is new RP_HAL.DMA_Channel (5);
   package Last is new RP_HAL.DMA_Channel (11);
   procedure Check_First is new Check (First);
   procedure Check_Middle is new Check (Middle);
   procedure Check_Last is new Check (Last);

   package Fast is new RP_HAL.Serial_DMA (RP_PAC.UART.UART0, Middle);

   Text   : constant String :=
     "this line is longer than the FIFO of the UART" & ASCII.LF;
   Line   : constant Storage_Array (1 .. Text'Length) :=
     [for I in Storage_Offset range 1 .. Text'Length =>
        Storage_Element (Character'Pos (Text (Positive (I))))];
   Status : Bus_Status;
begin
   Board.Start_Console;
   Check_First ("channel 0", 200);
   Check_Middle ("channel 5", 33);
   Check_Last ("channel 11", 1);

   Fast.Write (Line, Status);
   Board.Report ("UART with DMA", Status = Ok);

   Ada.Text_IO.Put_Line ("DONE");
end Demo_DMA;
