--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  MQ2_Checks -- the MQ-2 driver over a simulated sensor: the voltage of the
--  circuit is computed in floating point from the sensor's resistance, and
--  the driver has to find the resistance and the ratio again.
package MQ2_Checks
  with SPARK_Mode
is
   procedure Run (All_Ok : out Boolean);
end MQ2_Checks;
