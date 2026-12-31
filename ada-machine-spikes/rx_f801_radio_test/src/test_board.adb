--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with Machine.GPIO; use Machine.GPIO;

package body Test_Board
  with SPARK_Mode
is
   use ATmega328P;

   procedure Pull_SO_Up (On : Boolean) is
   begin
      MISO_Pin.Configure_Input (Pull_Up => On);
   end Pull_SO_Up;

   procedure Discharge_SO is
   begin
      MISO_Pin.Configure_Output (Low);
      Delays.Delay_Us (1);
      MISO_Pin.Configure_Input (Pull_Up => False);
   end Discharge_SO;

   Before : Critical_Section.Mask_State := Critical_Section.Enter;

   procedure Hold_Interrupts is
   begin
      Before := Critical_Section.Enter;
   end Hold_Interrupts;

   procedure Allow_Interrupts is
   begin
      Critical_Section.Leave (Before);
   end Allow_Interrupts;

   procedure Start_Write (To : EEPROM.Address; Data : Machine.Byte) is
   begin
      EEPROM.Start_Write (To, Data);
   end Start_Write;

   procedure Timer1_Overflow is
   begin
      Timer1.On_Overflow;
   end Timer1_Overflow;

   procedure Setup is
   begin
      CS_Pin.Configure_Output (High);
      SCK_Pin.Configure_Output (Low);
      MOSI_Pin.Configure_Output (Low);
      MISO_Pin.Configure_Input (Pull_Up => False);
      GDO0_Pin.Configure_Input (Pull_Up => False);
      LED.Configure_Output (High);
      Timer1.Enable;
      Critical_Section.Enable_Interrupts;
      Delays.Delay_Ms (20);                   --  the radio's power-up
   end Setup;

end Test_Board;
