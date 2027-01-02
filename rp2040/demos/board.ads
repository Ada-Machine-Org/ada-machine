--  SPDX-License-Identifier: Apache-2.0
--
--  The drivers that several demos use, and their pins: those that the Raspberry
--  Pi Pico has as defaults. They are at library level, because SPARK wants
--  volatile objects there.

with HAL;
with HAL.Text;
with RP_HAL.Serial;
with RP_PAC.UART;

package Board
  with SPARK_Mode
is
   package Console is new RP_HAL.Serial (RP_PAC.UART.UART0);
   --  At GPIO 0 and 1

   package Output is new HAL.Text (Console.Write);

   procedure Start_Console;

   procedure Report (Name : String; Good : Boolean);
   --  Writes "Name: ok" or "Name: FAILED"

end Board;
