--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  I2C_Checks -- Machine.Blocking.I2C over Mock_I2C_Port: every error on
--  the bus reaches the caller, also one that comes after the last push, and
--  the bus is free afterwards. Prints PASS/FAIL lines like Main.
package I2C_Checks
  with SPARK_Mode
is
   procedure Run (All_Ok : out Boolean);
end I2C_Checks;
