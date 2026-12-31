--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Spike 7 main: carry out what the computer asks for over the serial port
--  (tools/avr_isp.py, or any program that speaks STK500 version 1).
--
--  LED: a short flash every two seconds while there is nothing to do, on
--  while the ATmega328P is in programming mode: do not pull a wire then.
with ISP_Board; use ISP_Board;

procedure Main
  with SPARK_Mode
is
   use type Chip.Stage;

   --  The LED's, 0.1 s each if no command comes
   type Round is mod 20;
   Now : Round := 0;
begin
   Setup;
   loop
      Set_LED (Chip.Now /= Chip.Closed or else Now = 0);
      Server.Serve (Patience => 100);
      Now := Now + 1;
   end loop;
end Main;
