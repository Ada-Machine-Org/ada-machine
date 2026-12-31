--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Tests the radio chip of an RX-F801 once, stores the findings in the
--  EEPROM, and shows the verdict.
--
--    LED on             the test runs, or stores
--    half a second on,
--    half a second off  all checks passed
--    N short flashes,
--    then a pause       check N has failed (Radio_Report.Check, from 1)
with ATmega328P.Delays;
with Machine.GPIO; use Machine.GPIO;
with Radio_Report;
with Test_Board; use Test_Board;

procedure Radio_Test
  with SPARK_Mode, No_Return
is
   use Radio_Report;

   procedure Flash (On, Off : Machine.Milliseconds) is
   begin
      LED.Set (High);
      ATmega328P.Delays.Delay_Ms (On);
      LED.Set (Low);
      ATmega328P.Delays.Delay_Ms (Off);
   end Flash;

   Findings : Report;
begin
   Setup;
   Checks.Run (Findings);
   Store.Save (Findings);
   LED.Set (Low);
   ATmega328P.Delays.Delay_Ms (1_000);
   loop
      if Has_Failure (Findings.Results) then
         for C in Check'First .. First_Failure (Findings.Results) loop
            Flash (On => 150, Off => 250);
         end loop;
         ATmega328P.Delays.Delay_Ms (1_250);
      else
         Flash (On => 500, Off => 500);
      end if;
   end loop;
end Radio_Test;
