--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with ESP8266.UART0;
with Crash_Hook;
pragma Warnings (Off, "*internal GNAT unit*");
pragma Warnings (Off, "*non-portable*");
with System.Machine_Reset;              --  how the runtime itself stops
pragma Warnings (On, "*internal GNAT unit*");
pragma Warnings (On, "*non-portable*");
with System.Storage_Elements; use System.Storage_Elements;

package body Crash_Report is
   pragma Suppress (All_Checks);
   --  One that fails here would call On_Exception again.

   use type Fault_Reports.Word, Interfaces.C.int;

   --  The port may not be set up yet. That does no harm: once the runtime has
   --  set the clock, the boot loader's settings give 115200 baud too.
   procedure Put (C : Character) is
   begin
      while not ESP8266.UART0.Is_Tx_Ready loop
         null;
      end loop;
      ESP8266.UART0.Put_Frame (Character'Pos (C));
   end Put;

   procedure Put (Text : String) is
   begin
      for C of Text loop
         Put (C);
      end loop;
   end Put;

   procedure Put_Hex (Value : Fault_Reports.Word) is
      Digit : constant array (Fault_Reports.Word range 0 .. 15) of Character :=
        "0123456789ABCDEF";
      Rest  : Fault_Reports.Word := Value;
   begin
      for I in 1 .. 8 loop
         Put (Digit (Rest / 2**28));
         Rest := Rest * 16;
      end loop;
   end Put_Hex;

   procedure Put_Decimal (Value : Interfaces.C.int) is
   begin
      if Value >= 10 then
         Put_Decimal (Value / 10);
      end if;
      Put (Character'Val (Character'Pos ('0') + Value mod 10));
   end Put_Decimal;

   procedure Start_Line is
   begin
      Put ("ADA-MACHINE-CRASH: ");
   end Start_Line;

   procedure End_Line is
   begin
      Put (ASCII.CR & ASCII.LF);
   end End_Line;

   procedure On_Exception (File : System.Address; Line : Interfaces.C.int) is
      Next : System.Address := File;
   begin
      Crash_Hook.Make_Safe;
      Start_Line;
      Put ("exception ");
      loop
         declare
            C : Character with Import, Address => Next;
         begin
            exit when C = ASCII.NUL;
            Put (C);
         end;
         Next := Next + 1;
      end loop;
      Put (':');
      Put_Decimal (Line);
      End_Line;
      System.Machine_Reset.Stop;
   end On_Exception;

   procedure On_Fault (Report : Fault_Reports.Report) is
   begin
      Crash_Hook.Make_Safe;
      Start_Line;
      Put ("fault ");
      Put_Hex (Report.Number);
      Put (" cause ");
      Put_Hex (Report.Status);
      Put (" pc ");
      Put_Hex (Fault_Reports.Word (To_Integer (Report.PC)));
      Put (" address ");
      Put_Hex (Fault_Reports.Word (To_Integer (Report.Data_Address)));
      End_Line;
   end On_Fault;                          --  the runtime stops the program

end Crash_Report;
