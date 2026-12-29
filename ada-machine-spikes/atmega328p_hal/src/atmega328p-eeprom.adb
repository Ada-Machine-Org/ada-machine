--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with Interfaces; use Interfaces;
with System.Machine_Code; use System.Machine_Code;
with ATmega328P.Critical_Section;
with ATmega328P_PAC.EEPROM; use ATmega328P_PAC.EEPROM;

package body ATmega328P.EEPROM
  with SPARK_Mode
is

   function Is_Ready return Boolean is
      Control : constant Unsigned_8 := EECR;
   begin
      return (Control and EECR_EEPE) = 0;
   end Is_Ready;

   procedure Set_Address (To : Address) is
   begin
      EEARH := Unsigned_8 (To / 256);
      EEARL := Unsigned_8 (To mod 256);
   end Set_Address;

   procedure Read (From : Address; Data : out Machine.Byte) is
      Value : Unsigned_8;
   begin
      Set_Address (From);
      EECR := EECR_EERE;                       --  EEDR is valid at once
      Value := EEDR;
      Data := Machine.Byte (Value);
   end Read;

   --  EEPE counts only within four cycles after EEMPE, which takes these two
   --  instructions next to each other. EECR is I/O register 16#1F#, the last
   --  one SBI reaches: two cycles each.
   procedure Set_Program_Bits
     with Inline_Always, Global => (In_Out => EECR);

   procedure Set_Program_Bits
     with SPARK_Mode => Off    --  inline assembler
   is
   begin
      Asm ("sbi 0x1f, 2" & ASCII.LF & ASCII.HT & "sbi 0x1f, 1",
           Volatile => True);
   end Set_Program_Bits;

   procedure Start_Write (To : Address; Data : Machine.Byte) is
      Mask : Critical_Section.Mask_State;
   begin
      Set_Address (To);
      EEDR := Unsigned_8 (Data);
      Mask := Critical_Section.Enter;
      Set_Program_Bits;
      Critical_Section.Leave (Mask);
   end Start_Write;

end ATmega328P.EEPROM;
