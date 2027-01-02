--  SPDX-License-Identifier: Apache-2.0
--
--  The DMA controller copies memory with two channels, one of the first four
--  and one of the others, and sends a line with a third one

with Board;
with HAL;
with SAMD_HAL.DMA;
with SAMD_HAL.DMA_Channels;
with SAMD_HAL.Serial_DMA;
with SAMD_PAC.SERCOM;

procedure Demo_DMA
  with SPARK_Mode
is
   use type HAL.Bus_Status;
   use type HAL.Storage_Element;
   use type HAL.Storage_Array;
   use type HAL.Storage_Offset;

   package Sender is new
     SAMD_HAL.Serial_DMA
       (SAMD_PAC.SERCOM.SERCOM3,
        Channel => 11,
        Trigger => SAMD_HAL.DMA_Channels.SERCOM_Transmit (3));

   package Nobody is new
     SAMD_HAL.Serial_DMA
       (SAMD_PAC.SERCOM.SERCOM0,
        Channel => 3,
        Trigger => SAMD_HAL.DMA_Channels.SERCOM_Transmit (0));
   --  A SERCOM without a clock, so it never takes a byte

   procedure Check_Copy
     (Channel : SAMD_HAL.DMA.Channel_Number;
      Name    : String;
      Add     : HAL.Storage_Element);
   --  Copies 200 bytes, which depend on Add, in the middle of 210

   procedure Check_Copy
     (Channel : SAMD_HAL.DMA.Channel_Number;
      Name    : String;
      Add     : HAL.Storage_Element)
   is
      From   : HAL.Storage_Array (1 .. 200) := [others => 0];
      To     : HAL.Storage_Array (1 .. 210) := [others => 16#55#];
      Status : HAL.Bus_Status;
   begin
      for I in From'Range loop
         From (I) := HAL.Storage_Element (I) + Add;
      end loop;
      SAMD_HAL.DMA.Copy (Channel, From, To (6 .. 205), Status);
      Board.Output.Put (Name);
      Board.Output.Put (": ");
      Board.Output.Put (Board.Image (Status));
      Board.Output.Put_Line
        (if To (6 .. 205) = From
           and then (for all I in To'Range =>
                       I in 6 .. 205 or else To (I) = 16#55#)
         then ", equal"
         else ", not equal");
   end Check_Copy;

   Line : constant HAL.Storage_Array :=
     [1 => 16#44#, 2 => 16#4D#, 3 => 16#41#, 4 => 13, 5 => 10];
   --  "DMA"

   Status : HAL.Bus_Status;
begin
   Board.Start_Console;
   SAMD_HAL.DMA.Initialize;
   Check_Copy (0, "channel 0", Add => 1);
   Check_Copy (9, "channel 9", Add => 77);

   Board.Console.Flush;
   Sender.Write (Line, Status);
   Board.Output.Put ("sent: ");
   Board.Output.Put_Line (Board.Image (Status));
   Nobody.Write (Line, Status);
   Board.Output.Put ("sent to nobody: ");
   Board.Output.Put_Line (Board.Image (Status));
   Check_Copy (3, "channel 3 after that", Add => 13);
   Board.Output.Put_Line ("DONE");
   Board.Console.Flush;
end Demo_DMA;
