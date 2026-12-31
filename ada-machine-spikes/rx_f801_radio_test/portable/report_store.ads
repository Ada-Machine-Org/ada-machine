--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Report_Store -- one report in an EEPROM, from address 0 on. Waits for the
--  EEPROM: Save takes up to 0.7 s at 3.4 ms a byte.
--  Not a Machine.Blocking.Record_Store: tools/radio_report.py reads the report
--  at address 0, and one that is lost is made again by the next run.
with Machine.NVM.Generic_Byte_Memory;
with Radio_Report;
generic
   --  From address 0, 182 bytes at least.
   with package Memory is new Machine.NVM.Generic_Byte_Memory (<>);
package Report_Store
  with SPARK_Mode
is
   use type Memory.Address;
   pragma Compile_Time_Error
     (Memory.Address'First /= 0
        or else Memory.Address'Last < Radio_Report.Image_Size - 1,
      "the EEPROM is too small");

   --  Bytes that have their value already are not written. The run number is
   --  one more than that of the report before, or 1 if there is none.
   procedure Save (R : Radio_Report.Report);
end Report_Store;
