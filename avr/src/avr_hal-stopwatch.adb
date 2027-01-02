--  SPDX-License-Identifier: Apache-2.0
--
package body AVR_HAL.Stopwatch
  with SPARK_Mode
is

   procedure Start (Source : Tick_Source) is
   begin
      --  Mode 0 in both registers: the counter goes from 0 to 65_535
      T.TCCRB := (others => <>);
      T.TCCRA := (others => <>);
      T.TCNT := 0;
      --  Writing 1 clears the flag. The others stay as they are
      T.TIFR := (TOV => True, others => <>);
      T.TCCRB := (CS => Source, others => <>);
   end Start;

   procedure Read (Elapsed : out Ticks; Overflow : out Boolean) is
   begin
      Elapsed := T.TCNT;
      declare
         Flags : constant AVR_PAC.TC16.TIFR_Register := T.TIFR;
      begin
         Overflow := Flags.TOV;
      end;
   end Read;

   procedure Wait (Duration : Ticks) is
      First : constant Ticks := T.TCNT;
      Now   : Ticks;
   begin
      loop
         Now := T.TCNT;
         --  The difference is right also after the counter began again with 0
         exit when Now - First > Duration;
      end loop;
   end Wait;

end AVR_HAL.Stopwatch;
