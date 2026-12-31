--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  D16_Checks -- FrSky.D16's packets against captured ones, and
--  FrSky.Receiver with FrSky.D16 against a simulated transmitter of each
--  variant.
package D16_Checks
  with SPARK_Mode
is
   procedure Run (All_Ok : out Boolean);
end D16_Checks;
