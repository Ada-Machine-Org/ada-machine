--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Stepping_Clock -- a clock for Machine.Blocking.Delays (TODO/issue #4):
--  every read advances true time by 1/10 tick, and Now returns the whole
--  ticks, so a delay can start at any phase inside a tick. Elapsed counts
--  the true time in tenths of a tick since Start_At.
--  Not SPARK: Now has a side effect on purpose (a function with an In_Out
--  global), which is exactly what makes it a useful clock double here.
package Stepping_Clock
  with SPARK_Mode => Off
is
   type Ticks is mod 2 ** 32;
   Ticks_Per_Second : constant := 1_000;     --  one tick = 1 ms

   --  Begin at Phase tenths into a tick (0 .. 9).
   procedure Start_At (Phase : Natural);

   function Now return Ticks;

   function Elapsed return Natural;           --  tenths of a tick (0.1 ms)
end Stepping_Clock;
