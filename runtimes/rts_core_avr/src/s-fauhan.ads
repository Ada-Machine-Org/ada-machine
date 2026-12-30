--  SPDX-License-Identifier: GPL-3.0-or-later WITH GCC-exception-3.1
--
--  System.Fault_Handling for AVR: no faults, so none in the handler either

with System.Fault_Reports;

package System.Fault_Handling is
   pragma Preelaborate;

   procedure Finish (Report : System.Fault_Reports.Report)
     with No_Return;
   --  Calls the handler of the application, if there is one; then stops the
   --  program

end System.Fault_Handling;
