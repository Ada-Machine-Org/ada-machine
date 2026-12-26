--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Claim_Checks -- bus claims under contention (TODO.md #13, README §8.5):
--  two drivers on one I2C bus behind one arbiter. Prints PASS/FAIL lines
--  like Main.
package Claim_Checks
  with SPARK_Mode
is
   procedure Run (All_Ok : out Boolean);
end Claim_Checks;
