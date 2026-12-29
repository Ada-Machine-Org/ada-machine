--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Radio_Wiring_Checks -- CC2500 over Bitbang_SPI, stacked as spike 5 stacks
--  them, on three pins that are plain variables, MISO tied to MOSI. Being in
--  SPARK it is what makes GNATprove analyse both generics (Rx_Checks, which
--  tests their behaviour, is not).
package Radio_Wiring_Checks
  with SPARK_Mode, Abstract_State => Pins, Initializes => Pins
is
   procedure Run (All_Ok : out Boolean);
end Radio_Wiring_Checks;
