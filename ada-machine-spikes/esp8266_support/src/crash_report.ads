--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Crash_Report -- one line on the serial port when the program ends
--  unexpectedly. The runtime writes such a text only into a buffer in memory,
--  and the ESP8266 has no debug interface that could read it.
--
--    ADA-MACHINE-CRASH: exception envy_board.adb:27
--    ADA-MACHINE-CRASH: fault 00000009 cause 0000001C pc 40210C8B address ...
--
--  Both procedures take the place of the runtime's own, by their external
--  names (runtimes/docs/PROFILES.md there). They wait for the port alone, use
--  no variables, and stop the program: the LED keeps its state. Before that
--  they call Crash_Hook.Make_Safe, which every board crate has to supply, for
--  outputs that must not stay as they are.
with Fault_Reports;
with Interfaces.C;
with System;

package Crash_Report is

   --  A run-time check has failed. File ends with a zero.
   procedure On_Exception (File : System.Address; Line : Interfaces.C.int)
     with Export, Convention => C, No_Return,
          External_Name => "__gnat_last_chance_handler";

   --  The processor has refused an instruction or an address. The numbers are
   --  hexadecimal. Cause: 0 illegal instruction, 2 and 20 fetch, 3, 28 and 29
   --  (16#1C#, 16#1D#) load or store, 9 alignment.
   procedure On_Fault (Report : Fault_Reports.Report)
     with Export, Convention => C,
          External_Name => "__gnat_fault_handler";

end Crash_Report;
