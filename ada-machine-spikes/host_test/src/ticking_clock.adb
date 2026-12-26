--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
package body Ticking_Clock
  with SPARK_Mode => Off     --  Now has a side effect on purpose
is
   Count : Ticks := 0;

   function Now return Ticks is
   begin
      Count := Count + 1;
      return Count;
   end Now;
end Ticking_Clock;
