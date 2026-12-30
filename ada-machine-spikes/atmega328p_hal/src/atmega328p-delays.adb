--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with ATmega328P_HAL_Config;
with ATmega328P_PAC.Sleep; use ATmega328P_PAC.Sleep;
with System.Machine_Code; use System.Machine_Code;
with Interfaces; use Interfaces;

package body ATmega328P.Delays
  with SPARK_Mode
is

   --  No timer used (§10.1: AVR ZFP owns no tick -- a tick would
   --  confiscate one of the application's few timers). A busy loop
   --  calibrated by F_CPU, like avr-libc's util/delay.h.
   --
   --  The loop is inline assembler, so its length does not depend on the
   --  compiler or the optimisation level: SBIW (2 cycles) plus a taken
   --  BRNE (2 cycles) is exactly 4 cycles per pass. (A Volatile Ada
   --  counter, as before, took 18-19 cycles per pass instead of the 4
   --  assumed, so every delay was about 4.5 times too long.)
   Cycles_Per_Loop : constant := 4;

   --  Delay_Us waits in steps of at most 1 ms, so every count fits Spin's
   --  16-bit counter; computing the whole delay at once overflowed AVR's
   --  16-bit Integer above 8191 us at 16 MHz and returned almost at once.
   Cycles_Per_Ms : constant := ATmega328P_HAL_Config.F_CPU / 1_000;
   Loops_Per_Ms  : constant :=
     (Cycles_Per_Ms + Cycles_Per_Loop - 1) / Cycles_Per_Loop;
   pragma Compile_Time_Error
     (Loops_Per_Ms > 65_535, "F_CPU too high for a 16-bit 1 ms spin count");

   --  Declared separately from its body: Spin is called from Delay_Us,
   --  which stays in SPARK, and SPARK code may only call a SPARK_Mode
   --  Off subprogram that has its own SPARK-visible declaration. The body
   --  is inline assembler, outside the SPARK subset.
   --  Inline_Always (also on Delay_Us/Delay_Ms in the spec): the host
   --  stand-in build of this crate never calls them, so no out-of-line
   --  copy is emitted there and the host compiler never sees the AVR-only
   --  "w" register constraint -- same trick as Sleep_Idle.
   procedure Spin (Count : Unsigned_16)
     with Inline_Always, Global => null;

   procedure Spin (Count : Unsigned_16)
     with SPARK_Mode => Off
   is
      C : Unsigned_16 := Count;
   begin
      if C /= 0 then                --  a count of 0 would run 65_536 passes
         Asm ("1: sbiw %0, 1" & ASCII.LF & ASCII.HT & "brne 1b",
              Outputs  => Unsigned_16'Asm_Output ("=w", C),
              Inputs   => Unsigned_16'Asm_Input ("0", C),
              Volatile => True);
      end if;
   end Spin;

   procedure Delay_Us (Us : Machine.Microseconds) is
      use type Machine.Microseconds;
      --  Machine.Microseconds, not Natural: Us / 1_000 goes up to 2_147_483,
      --  past AVR's 16-bit Natural.
      Whole_Ms : Machine.Microseconds := Us / 1_000;
      Rest_Us  : constant Machine.Microseconds := Us mod 1_000;  --  0 .. 999
      --  Rounded up, so the wait is never shorter than asked for; at most
      --  999 * Cycles_Per_Ms, which fits 32 bits up to about 4 GHz.
      Rest_Cycles : constant Unsigned_32 :=
        (Unsigned_32 (Rest_Us) * Cycles_Per_Ms + 999) / 1_000;
   begin
      while Whole_Ms > 0 loop
         Spin (Loops_Per_Ms);
         Whole_Ms := Whole_Ms - 1;
      end loop;
      Spin (Unsigned_16 ((Rest_Cycles + Cycles_Per_Loop - 1)
                         / Cycles_Per_Loop));
   end Delay_Us;

   procedure Delay_Ms (Ms : Machine.Milliseconds) is
   begin
      for I in 1 .. Ms loop
         Spin (Loops_Per_Ms);
      end loop;
   end Delay_Ms;

   procedure Sleep_Idle
     with SPARK_Mode => Off  --  inline asm ("sleep") is outside the SPARK subset
   is
   begin
      SMCR := SMCR_SE;                 --  SM[2:0] = 000 (idle) after reset
      Asm ("sleep", Volatile => True);
      SMCR := SMCR and not SMCR_SE;     --  disarm: SE is a one-shot arm bit
   end Sleep_Idle;

end ATmega328P.Delays;
