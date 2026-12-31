--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
package body Radio_Rig
  with SPARK_Mode => Off
is
   Busy : Natural := 0;                       --  so many more questions

   function Is_Ready return Boolean is
   begin
      if Busy > 0 then
         Busy := Busy - 1;
      end if;
      return Busy = 0;
   end Is_Ready;

   procedure Read (From : EEPROM_Address; Data : out Byte) is
   begin
      if Busy > 0 then
         Mistakes := Mistakes + 1;
      end if;
      Data := EEPROM (Natural (From) + 1);
   end Read;

   procedure Start_Write (To : EEPROM_Address; Data : Byte) is
   begin
      if Busy > 0 then
         Mistakes := Mistakes + 1;
      end if;
      EEPROM (Natural (To) + 1) := Data;
      Writes := Writes + 1;
      Busy := 3;
   end Start_Write;
end Radio_Rig;
