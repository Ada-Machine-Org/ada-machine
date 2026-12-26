--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Interface_Checks -- peripherals with several interfaces (TODO.md #14,
--  README §8.6): Tier B switching between two interfaces of one class
--  behind the bus-claim arbiter, plus a conformance instantiation of the
--  Machine.UART.Generic_Modem_Lines companion signature. Prints PASS/FAIL
--  lines like Main.
package Interface_Checks
  with SPARK_Mode
is
   procedure Run (All_Ok : out Boolean);
end Interface_Checks;
