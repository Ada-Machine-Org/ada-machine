--  SPDX-License-Identifier: Apache-2.0
--
--  Copies memory with each of the 8 streams of DMA2, and compares the copy
--  with the source. Then it sends a text with DMA1.

with HAL;
with HAL.Text;
with STM32_HAL.DMA_Copy;
with STM32_HAL.DMA_Serial;
with STM32_HAL.DMA_Stream;
with STM32_HAL.Pin;
with STM32_HAL.Port_A;
with STM32_HAL.Serial;
with STM32_PAC.DMA;
with STM32_PAC.USART;

procedure DMA
  with SPARK_Mode
is
   use type HAL.Bus_Status;
   use type HAL.Storage_Array;
   use type HAL.Storage_Element;
   use type HAL.Storage_Offset;

   package TX is new STM32_HAL.Pin (STM32_HAL.Port_A.Port, 2);
   package Port is new STM32_HAL.Serial (STM32_PAC.USART.USART2);
   package Output is new HAL.Text (Port.Write);

   Length : constant := 301;
   Edge   : constant := 16#EE#;

   Source : HAL.Storage_Array (1 .. Length) := [others => 0];
   Target : HAL.Storage_Array (0 .. Length + 1);
   --  One byte more on each side, which the DMA must not change

   generic
      Number : STM32_HAL.Stream_Number;
   procedure Test;

   procedure Test is
      package Stream is new
        STM32_HAL.DMA_Stream (STM32_PAC.DMA.DMA2, Number);
      procedure Copy is new STM32_HAL.DMA_Copy (Stream);
      Status : HAL.Bus_Status;
   begin
      for I in Source'Range loop
         Source (I) :=
           HAL.Storage_Element ((I + 7 * HAL.Storage_Offset (Number)) mod 251);
      end loop;
      Target := [others => Edge];
      Copy (Source, Target (1 .. Length), Status);
      Output.Put_Line
        ("stream"
         & Number'Image
         & (if Status /= HAL.Ok
            then " FAILED: bus error"
            elsif Target (1 .. Length) /= Source
            then " FAILED: other bytes"
            elsif Target (0) /= Edge or else Target (Length + 1) /= Edge
            then " FAILED: too many bytes"
            else " copies"));
   end Test;

   procedure Test_0 is new Test (0);
   procedure Test_1 is new Test (1);
   procedure Test_2 is new Test (2);
   procedure Test_3 is new Test (3);
   procedure Test_4 is new Test (4);
   procedure Test_5 is new Test (5);
   procedure Test_6 is new Test (6);
   procedure Test_7 is new Test (7);

   package Stream is new STM32_HAL.DMA_Stream (STM32_PAC.DMA.DMA1, 6);
   package Sender is new
     STM32_HAL.DMA_Serial
       (STM32_PAC.USART.USART2,
        Stream,
        Channel => 4,
        Wait    => Stream.Wait);

   Ignored : HAL.Bus_Status;
   procedure Write (Data : HAL.Storage_Array)
   with Pre => Data'Length in HAL.Transfer_Length;

   procedure Write (Data : HAL.Storage_Array) is
   begin
      Sender.Write (Data, Ignored);
   end Write;

   Text : constant String := "sent with a DMA";
   Line : HAL.Storage_Array (1 .. Text'Length + 2) := [others => 0];

begin
   TX.Configure_Function (7);
   Port.Configure (Clock => 42_000_000, Baud => 115_200);
   Test_0;
   Test_1;
   Test_2;
   Test_3;
   Test_4;
   Test_5;
   Test_6;
   Test_7;

   for I in Text'Range loop
      Line (HAL.Storage_Offset (I)) := Character'Pos (Text (I));
   end loop;
   Line (Line'Last - 1 .. Line'Last) := [13, 10];
   Sender.Configure;
   Write (Line);
   Write (Line);
   Output.Put_Line (if Ignored = HAL.Ok then "DONE" else "FAILED");
end DMA;
