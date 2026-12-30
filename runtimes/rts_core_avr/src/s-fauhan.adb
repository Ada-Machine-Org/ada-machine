--  SPDX-License-Identifier: GPL-3.0-or-later WITH GCC-exception-3.1
with System.Machine_Reset;

package body System.Fault_Handling is

   procedure Application_Handler (Report : System.Fault_Reports.Report)
     with Import, Convention => C, External_Name => "__gnat_fault_handler";

   ------------
   -- Finish --
   ------------

   procedure Finish (Report : System.Fault_Reports.Report) is
   begin
      Application_Handler (Report);
      System.Machine_Reset.Stop;
   end Finish;

end System.Fault_Handling;
