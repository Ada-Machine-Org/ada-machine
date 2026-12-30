--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Bitbang_I2C_Checks -- Machine.Blocking.Bitbang_I2C against the simulated
--  wires of Mock_SHT30: results, every error, and a free bus after each.
package Bitbang_I2C_Checks
  with SPARK_Mode
is
   procedure Run (All_Ok : out Boolean);
end Bitbang_I2C_Checks;
