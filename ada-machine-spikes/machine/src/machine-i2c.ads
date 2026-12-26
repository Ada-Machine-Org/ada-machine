--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  I2C class vocabulary. Signatures live beneath as generic children.
package Machine.I2C
  with Pure, SPARK_Mode
is
   type Address_7_Bit is range 0 .. 16#7F#;   --  unshifted, as in datasheets

   --  L2 status: no Timed_Out, no Busy -- L2 never waits and cannot
   --  observe contention between drivers (§8.5).
   type Bus_Status is
     (Ok, Nack_Address, Nack_Data, Arbitration_Lost, Bus_Error, Other_Error);

   --  Bounded-transaction outcome (blocking calls, async completion).
   --  Busy: a bus claim (§8.5) was refused because another driver holds
   --  the bus.
   type Transaction_Status is
     (Ok, Timed_Out, Busy,
      Nack_Address, Nack_Data, Arbitration_Lost, Bus_Error, Other_Error);

   --  Common configuration (§8.5): only the settings nearly every
   --  controller and device share. Anything else is native L2
   --  configuration (D8). I2C normally runs one speed per bus, fixed by
   --  the board, so a driver's Config usually just asserts agreement.
   type Bus_Speed is
     (Standard_Mode,     --  100 kHz
      Fast_Mode,         --  400 kHz
      Fast_Mode_Plus);   --  1 MHz
   type Config is record
      Speed : Bus_Speed := Standard_Mode;
   end record;
end Machine.I2C;
