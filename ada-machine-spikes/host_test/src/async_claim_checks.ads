--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Async_Claim_Checks -- the asynchronous bus claim (TODO.md #13, README
--  §8.5): queued requests granted through On_Grant, round-robin, one slot
--  per device, deferred interface switches. Prints PASS/FAIL lines like
--  Main.
package Async_Claim_Checks
  with SPARK_Mode
is
   procedure Run (All_Ok : out Boolean);
end Async_Claim_Checks;
