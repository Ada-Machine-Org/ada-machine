--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  AVR_ISP.STK500 -- the programmer's side of STK500 version 1 (Atmel,
--  application note AVR061), as far as an ATmega328P needs it.
--
--  A command is its number, a body whose length follows from the number, and
--  16#20#. The answer is 16#14#, data, 16#10#. Different from AVR061:
--    - Every answer has the full length of a good one, zeros in place of
--      missing data; only the last byte tells: 16#10# done, 16#11# refused or
--      failed. Parameter 16#A1# then has the reason.
--    - UNIVERSAL takes only instructions that read. Commands that write
--      fuses, lock bits or EEPROM are understood and refused.
--    - PROG_PAGE takes whole pages of the flash only.
--  Load_Address counts words for the flash and bytes for the EEPROM.
--
--  Whatever is not a command, is cut off or arrives damaged: everything is
--  dropped until the line has been quiet for 20 ms, then the answer is
--  16#15#. The computer synchronises with GET_SYNC.
with Machine.UART.Generic_Port, Machine.Generic_Clock;
with AVR_ISP.Target;
generic
   with package Chip  is new AVR_ISP.Target (<>);
   with package Port  is new Machine.UART.Generic_Port (<>);
   with package Clock is new Machine.Generic_Clock (<>);
package AVR_ISP.STK500
  with SPARK_Mode
is
   --  Without a command for this long, the session ends and all lines are let
   --  go.
   Session_Limit_Ms : constant := 5_000;

   --  Parameters of our own
   Parm_Firmware   : constant Byte := 16#A0#;    --  is Firmware_Mark
   Parm_Outcome    : constant Byte := 16#A1#;    --  position of the last one
   Parm_Half_Clock : constant Byte := 16#A2#;    --  in us
   Firmware_Mark   : constant Byte := 16#37#;

   --  Handles one command. Returns after Patience at the latest if none
   --  comes; call it again and again.
   procedure Serve (Patience : Milliseconds);

end AVR_ISP.STK500;
