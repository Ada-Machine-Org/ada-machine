--  SPDX-License-Identifier: Apache-2.0
--
package body Interrupt_Board
  with SPARK_Mode
is

   protected body Ready is
      procedure Open is
      begin
         Is_Open := True;
      end Open;

      entry Wait when Is_Open is
      begin
         Is_Open := False;
      end Wait;
   end Ready;

   task body Sender is
   begin
      loop
         Ready.Wait;
         for Value in HAL.Storage_Element range 0 .. 199 loop
            Port.Write (Value);
         end loop;
      end loop;
   end Sender;

end Interrupt_Board;
