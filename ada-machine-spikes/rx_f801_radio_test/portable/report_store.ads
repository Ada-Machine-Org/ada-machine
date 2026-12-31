--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Report_Store -- one report in an EEPROM, from address 0 on. Waits for the
--  EEPROM: Save takes up to 0.7 s at 3.4 ms a byte.
with Machine;
with Radio_Report;
generic
   type Address is range <>;                  --  from 0, 182 bytes at least
   with function  Is_Ready return Boolean;
   with procedure Read (From : Address; Data : out Machine.Byte);
   with procedure Start_Write (To : Address; Data : Machine.Byte);
package Report_Store
  with SPARK_Mode
is
   pragma Compile_Time_Error
     (Address'First /= 0 or else Address'Last < Radio_Report.Image_Size - 1,
      "the EEPROM is too small");

   --  Bytes that have their value already are not written. The run number is
   --  one more than that of the report before, or 1 if there is none.
   procedure Save (R : Radio_Report.Report);
end Report_Store;
