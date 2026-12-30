--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Xtensa (ESP8266): mask interrupts, then `waiti` forever. It waits for an
--  interrupt above the given level, and there is none above 15.
--  Inline assembly is outside the SPARK subset, hence SPARK_Mode Off on
--  the body (the spec stays SPARK-visible).
with System.Machine_Code; use System.Machine_Code;

package body Spike_Halt
  with SPARK_Mode => Off
is
   procedure Halt is
   begin
      loop
         Asm ("waiti 15", Volatile => True);
      end loop;
   end Halt;
end Spike_Halt;
