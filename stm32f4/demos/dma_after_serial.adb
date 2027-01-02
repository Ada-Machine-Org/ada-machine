--  SPDX-License-Identifier: Apache-2.0
--
--  The end of STM32_HAL.DMA_Serial.Write when a byte of STM32_HAL.Serial is
--  still on its way, at the moments around its end. After Write, all is on the wire.
--  So the flag TC must not come again after the program has cleared it.

with HAL;
with HAL.Text;
with STM32_HAL.DMA_Serial;
with STM32_HAL.DMA_Stream;
with STM32_HAL.Pin;
with STM32_HAL.Port_A;
with STM32_HAL.Serial;
with STM32_PAC.DMA;
with STM32_PAC.USART;

procedure DMA_After_Serial
  with SPARK_Mode
is
   use type HAL.Bus_Status;

   package TX is new STM32_HAL.Pin (STM32_HAL.Port_A.Port, 2);
   package Port is new STM32_HAL.Serial (STM32_PAC.USART.USART2);
   package Output is new HAL.Text (Port.Write);
   package Stream is new STM32_HAL.DMA_Stream (STM32_PAC.DMA.DMA1, 6);
   package Sender is new
     STM32_HAL.DMA_Serial
       (STM32_PAC.USART.USART2,
        Stream,
        Channel => 4,
        Wait    => Stream.Wait);

   procedure Look (Turns : Positive; Ended : out Boolean);
   --  Reads SR so many times. Ended: TC was set in one of them

   procedure Wait (Turns : Positive);
   --  As long as Look, but without reading SR: reading SR and then writing DR
   --  also clears TC, and this would hide the mistake

   procedure Look (Turns : Positive; Ended : out Boolean) is
      Flags : STM32_PAC.USART.SR_Register;
   begin
      Ended := False;
      for Turn in 1 .. Turns loop
         Flags := STM32_PAC.USART.USART2.SR;
         Ended := Ended or Flags.TC;
      end loop;
   end Look;

   procedure Wait (Turns : Positive) is
   begin
      for Turn in 1 .. Turns loop
         declare
            Unused : constant STM32_PAC.USART.BRR_Register :=
              STM32_PAC.USART.USART2.BRR;
         begin
            null;
         end;
      end loop;
   end Wait;

   Rounds : constant := 200;
   --  In each round, DMA_Serial.Write starts a little later. The first time is
   --  so chosen that the byte of Serial ends in one of them

   Early  : Natural := 0;
   Status : HAL.Bus_Status;
   Ended  : Boolean;
   Length : Positive := 1;
   --  Of one byte, in turns of Wait
begin
   TX.Configure_Function (7);
   Port.Configure (Clock => 42_000_000, Baud => 115_200);
   Sender.Configure;
   while Length < 10_000 loop
      Port.Write (HAL.Storage_Element'(16#2E#));
      Wait (Length);
      Look (1, Ended);
      exit when Ended;
      Port.Flush;
      Length := Length + 20;
   end loop;

   for Round in 1 .. Rounds loop
      pragma Loop_Invariant (Early < Round);
      Port.Write (HAL.Storage_Element'(16#2E#));
      Wait (Integer'Max (Length - Rounds / 2, 0) + Round);
      Sender.Write ([16#2D#, 16#2D#], Status);
      STM32_PAC.USART.USART2.SR :=
        (TC     => False,
         RXNE   => True,
         LBD    => True,
         CTS    => True,
         others => <>);
      --  Longer than two bytes
      Look (2 * Length + 100, Ended);
      if Ended or Status /= HAL.Ok then
         Early := Early + 1;
      end if;
      --  TC again for the next round
      Port.Write (HAL.Storage_Element'(16#2E#));
      Port.Flush;
   end loop;
   Output.Put_Line ("");
   Output.Put_Line
     (if Early = 0
      then "DONE"
      else "FAILED:" & Early'Image & " times too early");
end DMA_After_Serial;
