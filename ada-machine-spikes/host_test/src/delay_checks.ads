--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Delay_Checks -- Machine.Blocking.Delays over Stepping_Clock (issue #4):
--  each delay must last at least as long as asked, whatever the phase
--  inside a tick at which it starts. Prints PASS/FAIL lines like Main.
package Delay_Checks
  with SPARK_Mode
is
   procedure Run (All_Ok : out Boolean);
end Delay_Checks;
