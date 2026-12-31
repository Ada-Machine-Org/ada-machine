--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with Interfaces; use Interfaces;
with System.Machine_Code; use System.Machine_Code;
with ATmega328P_PAC.Watchdog; use ATmega328P_PAC.Watchdog;

package body ATmega328P.Watchdog
  with SPARK_Mode, Refined_State => (Count => null)  --  not a register
is

   procedure Take_Reset_Causes (Why : out Reset_Causes) is
      Flags : constant Unsigned_8 := MCUSR;
   begin
      MCUSR := 0;
      Why := (Power_On  => (Flags and MCUSR_PORF) /= 0,
              Reset_Pin => (Flags and MCUSR_EXTRF) /= 0,
              Brown_Out => (Flags and MCUSR_BORF) /= 0,
              Watchdog  => (Flags and MCUSR_WDRF) /= 0);
   end Take_Reset_Causes;

   procedure Serve
     with SPARK_Mode => Off    --  inline assembler
   is
   begin
      Asm ("wdr", Volatile => True);
   end Serve;

   --  The second write counts only within four cycles after the first, which
   --  takes these two instructions next to each other: two cycles each.
   procedure Write_Timed (First, Second : Unsigned_8)
     with Inline_Always, Global => (Output => WDTCSR);

   procedure Write_Timed (First, Second : Unsigned_8)
     with SPARK_Mode => Off    --  inline assembler
   is
   begin
      Asm ("sts 0x60, %0" & ASCII.LF & ASCII.HT & "sts 0x60, %1",
           Inputs   => (Unsigned_8'Asm_Input ("r", First),
                        Unsigned_8'Asm_Input ("r", Second)),
           Volatile => True);
   end Write_Timed;

   function Prescaler (T : Time_Out) return Unsigned_8 is
     (Unsigned_8 (Time_Out'Pos (T) mod 8) * WDTCSR_WDP
      + Unsigned_8 (Time_Out'Pos (T) / 8) * WDTCSR_WDP3);

   procedure Enable (After : Time_Out) is
      Mask : constant Critical_Section.Mask_State := Critical_Section.Enter;
   begin
      Serve;                   --  the count must not run out in between
      Write_Timed (WDTCSR_WDCE + WDTCSR_WDE, WDTCSR_WDE + Prescaler (After));
      Serve;                   --  the whole new time from here. simavr 1.7
                               --  does not take the new one over without this
      Critical_Section.Leave (Mask);
   end Enable;

   procedure Back_To_Reset is
      Mask : constant Critical_Section.Mask_State := Critical_Section.Enter;
   begin
      Serve;
      Write_Timed (WDTCSR_WDCE + WDTCSR_WDE, 0);
      Serve;
      Critical_Section.Leave (Mask);
   end Back_To_Reset;

end ATmega328P.Watchdog;
