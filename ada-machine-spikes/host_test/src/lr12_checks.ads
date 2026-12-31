--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  LR12_Checks -- FrSky.LR12's coding and packets, and FrSky.Receiver with
--  FrSky.LR12 and with FrSky.Auto against a simulated transmitter.
package LR12_Checks
  with SPARK_Mode
is
   procedure Run (All_Ok : out Boolean);
end LR12_Checks;
