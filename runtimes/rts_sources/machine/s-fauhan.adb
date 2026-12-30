--  SPDX-License-Identifier: GPL-3.0-or-later WITH GCC-exception-3.1
with System.Console;
with System.Machine_Reset;

package body System.Fault_Handling is

   type State is mod 2 ** 32;

   First  : constant State := 16#FA17_0001#;
   Second : constant State := 16#FA17_0002#;

   Now : State := 0
     with Volatile;
   --  Numbers that memory does not hold by chance: a fault can come before the
   --  start code has cleared it

   procedure Application_Handler (Report : System.Fault_Reports.Report)
     with Import, Convention => C, External_Name => "__gnat_fault_handler";

   -----------
   -- Start --
   -----------

   procedure Start is
   begin
      if Now = First then
         Now := Second;

         if System.Console.Has_Output then
            for C of String'(ASCII.LF & "fault in the fault handler" & ASCII.LF)
            loop
               System.Console.Put (C);
            end loop;
         end if;

         System.Machine_Reset.Stop;

      elsif Now = Second then
         System.Machine_Reset.Stop;
      end if;

      Now := First;
   end Start;

   ------------
   -- Finish --
   ------------

   procedure Finish (Report : System.Fault_Reports.Report) is
   begin
      Application_Handler (Report);
      System.Machine_Reset.Stop;
   end Finish;

end System.Fault_Handling;
