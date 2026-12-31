--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Rx_Checks -- spike 5's portable parts: CC2500, FrSky.Receiver with
--  FrSky.D8 and FrSky.Auto, Bitbang_SPI and Pulse_Train.
package Rx_Checks
  with SPARK_Mode
is
   procedure Run (All_Ok : out Boolean);
end Rx_Checks;
