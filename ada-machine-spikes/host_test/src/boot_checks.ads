--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Boot_Checks -- the boot loader of the RX-F801 with a simulated flash, and
--  a line on which tools, noise and sensors send.
package Boot_Checks
  with SPARK_Mode
is
   procedure Run (All_Ok : out Boolean);
end Boot_Checks;
