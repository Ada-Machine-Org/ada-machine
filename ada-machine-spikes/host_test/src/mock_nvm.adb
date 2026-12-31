--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
package body Mock_NVM
  with SPARK_Mode => Off
is
   type Supply is (Good, Failing, Gone);
   Power : Supply := Good;
   Left  : Natural := 0;
   Torn  : Byte := 0;

   --  So many more questions; at first as after a reset during a write.
   Busy  : Natural := 3;

   procedure Fail_After (Left : Natural; Torn : Byte) is
   begin
      Power := Failing;
      Mock_NVM.Left := Left;
      Mock_NVM.Torn := Torn;
   end Fail_After;

   function Has_Failed return Boolean is (Power = Gone);

   procedure Power_Up is
   begin
      Power := Good;
      Busy := 3;
      Writes := 0;
   end Power_Up;

   function Is_Ready return Boolean is
   begin
      if Busy > 0 then
         Busy := Busy - 1;
      end if;
      return Busy = 0;
   end Is_Ready;

   procedure Read (From : Address; Data : out Byte) is
   begin
      if Busy > 0 then
         Mistakes := Mistakes + 1;
      end if;
      Data := Cells (From);
   end Read;

   procedure Start_Write (To : Address; Data : Byte) is
      Value : Byte := Data;
   begin
      if Busy > 0 then
         Mistakes := Mistakes + 1;
      end if;
      Busy := 3;
      case Power is
         when Good =>
            null;
         when Gone =>
            return;
         when Failing =>
            if Left = 0 then
               Power := Gone;
               Value := Torn;
            else
               Left := Left - 1;
            end if;
      end case;
      Writes := Writes + 1;
      if not Worn (To) then
         Cells (To) := Value;
      end if;
   end Start_Write;
end Mock_NVM;
