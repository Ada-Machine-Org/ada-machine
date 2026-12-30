with Fault_Reports;

package Fault_Handler is

   procedure Handle (Report : Fault_Reports.Report)
     with Export, Convention => C, External_Name => "__gnat_fault_handler";

   procedure Fail with No_Inline;
   --  Reads where nothing is

end Fault_Handler;
