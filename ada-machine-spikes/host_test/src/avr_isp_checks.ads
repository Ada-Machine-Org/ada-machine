--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Avr_Isp_Checks -- AVR_ISP.Target and AVR_ISP.STK500 against a simulated
--  ATmega328P that sees only the edges of four wires.
package Avr_Isp_Checks
  with SPARK_Mode
is
   procedure Run (All_Ok : out Boolean);
end Avr_Isp_Checks;
