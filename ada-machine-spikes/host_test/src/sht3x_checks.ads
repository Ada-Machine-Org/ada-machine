--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  SHT3x_Checks -- the driver SHT3x over Machine.Blocking.Bitbang_I2C and
--  Mock_SHT30: results, every error, and a free bus after each of them.
package SHT3x_Checks
  with SPARK_Mode
is
   procedure Run (All_Ok : out Boolean);
end SHT3x_Checks;
