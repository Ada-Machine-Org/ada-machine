--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  ATmega328P.Watchdog -- a timer with an oscillator of its own that resets
--  the processor unless it is served in time; and why the last reset
--  happened.
--
--  After a reset by the watchdog it stays on, with the shortest time-out, 16
--  ms. Enable has to come within that time, so call it first of all.
--
--  The time-outs are nominal: 2048 cycles of 128 kHz for the shortest, twice
--  as many for each next one. The datasheet calls them typical and gives no
--  limits; the oscillator depends on the supply and the temperature. Leave a
--  wide margin.
with ATmega328P.Critical_Section;
with ATmega328P_PAC.Watchdog;

package ATmega328P.Watchdog
  with Preelaborate, SPARK_Mode,
       Abstract_State => (Count with External => (Async_Readers,
                                                  Async_Writers)),
       Initializes    => Count
is
   package Regs renames ATmega328P_PAC.Watchdog;

   --  More than one can be True. All are False if somebody has cleared the
   --  flags before, such as a boot loader.
   type Reset_Causes is record
      Power_On, Reset_Pin, Brown_Out, Watchdog : Boolean;
   end record;

   --  Clears them, so that the next reset is told apart from this one.
   procedure Take_Reset_Causes (Why : out Reset_Causes)
     with Global => (In_Out => Regs.MCUSR);

   type Time_Out is (T_16_Ms, T_32_Ms, T_64_Ms, T_125_Ms, T_250_Ms, T_500_Ms,
                     T_1_S, T_2_S, T_4_S, T_8_S);

   --  From now on, reset the processor when Serve has not been called for
   --  this long. Whether the watchdog was on before does not matter.
   --  Inline_Always, on both: see ATmega328P.Delays.Spin.
   procedure Enable (After : Time_Out)
     with Inline_Always,
          Global => (Output => (Regs.WDTCSR, Count, Critical_Section.State));

   --  As after a reset: off, unless the watchdog was the cause of the last
   --  one and Take_Reset_Causes has not been called since. Then it stays on,
   --  with 16 ms. For a boot loader, before it starts the program.
   procedure Back_To_Reset
     with Inline_Always,
          Global => (Output => (Regs.WDTCSR, Count, Critical_Section.State));

   procedure Serve
     with Inline_Always, Global => (Output => Count);
end ATmega328P.Watchdog;
