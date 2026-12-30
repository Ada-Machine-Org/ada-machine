with Ada.Text_IO;
with Nowhere;
with System;
with System.Storage_Elements; use System.Storage_Elements;

package body Fault_Handler is

   use type System.Address;

   ----------
   -- Fail --
   ----------

   procedure Fail is
      Wrong : Integer with Volatile, Import, Address => Nowhere.Address;
      Value : Integer;
   begin
      Value := Wrong;
      Ada.Text_IO.Put_Line ("still running" & Value'Image);
   end Fail;

   ------------
   -- Handle --
   ------------

   procedure Handle (Report : Fault_Reports.Report) is
      use type Fault_Reports.Word;
   begin
      Ada.Text_IO.Put_Line ("own fault handler");

      if Report.Number = 0 then
         Ada.Text_IO.Put_Line ("FAILED: no number");
      end if;

      if Report.PC - Fail'Address not in 0 .. 100 then
         Ada.Text_IO.Put_Line ("FAILED: not the place of the fault");
      end if;

      if Report.Data_Address = Nowhere.Address then
         Ada.Text_IO.Put_Line ("the address is right");
      elsif Report.Data_Address = System.Null_Address then
         Ada.Text_IO.Put_Line ("the address is not known");
      else
         Ada.Text_IO.Put_Line ("FAILED: wrong address");
      end if;

      Fail;
   end Handle;

end Fault_Handler;
