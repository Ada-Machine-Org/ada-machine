--  SPDX-License-Identifier: GPL-3.0-or-later WITH GCC-exception-3.1
--
--  System.Fault_Handling: what is the same after a fault on every processor.
--  System.Faults of the processor calls Start, writes its line and ends with
--  Finish.

with System.Fault_Reports;

package System.Fault_Handling is
   pragma Preelaborate;

   procedure Start;
   --  Returns for the first fault only. One while that is being handled stops
   --  the program.

   procedure Finish (Report : System.Fault_Reports.Report)
     with No_Return;
   --  Calls the handler of the application, if there is one; then stops the
   --  program

end System.Fault_Handling;
