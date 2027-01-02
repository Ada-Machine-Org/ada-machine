--  SPDX-License-Identifier: Apache-2.0
--
--  The timer: changes the pin PD7 after a millisecond, and measures how long a
--  byte takes on the UART

with AVR_HAL.Pin;
with AVR_HAL.Stopwatch;
with AVR_PAC.PORT;
with AVR_PAC.TC16;
with Board;

procedure Timing is
   package Lamp is new AVR_HAL.Pin (AVR_PAC.PORT.PORTD, Number => 7);
   package Watch is new AVR_HAL.Stopwatch (AVR_PAC.TC16.TC1);

   use type Watch.Ticks;

   Elapsed  : Watch.Ticks;
   Overflow : Boolean;
begin
   Board.Console.Configure (Board.Clock, Board.Baud);
   Lamp.Make_Output;
   Watch.Start (AVR_PAC.TC16.RUNNING_CLK_64);
   for I in 1 .. 4 loop
      Lamp.Toggle;
      --  250 * 64 cycles
      Watch.Wait (250);
   end loop;

   Board.Console.Flush;
   Watch.Start (AVR_PAC.TC16.RUNNING_CLK_8);
   Board.Output.Put ("a byte");
   Board.Console.Flush;
   Watch.Read (Elapsed, Overflow);
   Board.Output.Put_Line
     (" takes" & Watch.Ticks'Image (Elapsed / 2 / 6) & " us");
   Watch.Start (AVR_PAC.TC16.RUNNING_NO_PRESCALING);
   Board.Output.Put_Line ("these letters take more than 4 ms");
   Watch.Read (Elapsed, Overflow);
   Board.Output.Put_Line (if Overflow then "DONE" else "FAILED");
end Timing;
