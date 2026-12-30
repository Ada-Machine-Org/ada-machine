--  SPDX-License-Identifier: GPL-3.0-or-later WITH GCC-exception-3.1
with System.Console;
with System.Fault_Handling;
with System.Fault_Reports;

package body System.Faults is

   ------------
   -- Handle --
   ------------

   procedure Handle is
      Nothing : System.Fault_Reports.Report;
   begin
      if System.Console.Has_Output then
         for C of String'(ASCII.LF & "interrupt without handler" & ASCII.LF)
         loop
            System.Console.Put (C);
         end loop;
      end if;

      System.Fault_Handling.Finish (Nothing);
   end Handle;

end System.Faults;
