--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Radio_Test_Checks -- the test of the RX-F801's radio chip, tested on a
--  simulated chip that is sound, or broken in one way or another.
package Radio_Test_Checks
  with SPARK_Mode
is
   procedure Run (All_Ok : out Boolean);
end Radio_Test_Checks;
