--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Test-mode hook, test build (ADA_MACHINE_TEST_MODE=on): try both sensors,
--  write one verdict line in the form of the other spikes, and halt.
--
--    ADA-MACHINE-TEST: PASS
--    ADA-MACHINE-TEST: FAIL <reason-code>
--
--  The reason codes:
--    SHT30-<S>     the driver ended with the Device_Status <S>
--    SHT30-HEATER  the heater's status bit does not follow the command
--    RANGE-TEMP    outside of what the sensor measures, -40 .. 125 degrees
--    ADC-TIMED_OUT the converter does not finish
--    ADC-ZERO      reading 0 | ADC-FULL  reading 1023: the MQ-2's output is
--                  neither, cold or warm
--
--  A PASS says that the parts answer, not that their values are right: the
--  log before the verdict has the values.
package Test_Run
  with SPARK_Mode
is
   Enabled : constant Boolean := True;
   procedure Run_And_Halt
     with No_Return;
end Test_Run;
