--  SPDX-License-Identifier: Apache-2.0

with RP_HAL.Chip;

package body Interrupt_Board
  with SPARK_Mode
is

   procedure Start_Console is
   begin
      Console.Configure (Clock => RP_HAL.Chip.Clock, Baud => 115_200);
      Console.Connect_Pins (TX => 0, RX => 1);
   end Start_Console;

end Interrupt_Board;
