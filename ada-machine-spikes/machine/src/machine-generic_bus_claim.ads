--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  §8.5: exclusive tenure of a shared bus by one driver across several
--  transfers (a "bus claim"). An L3 concern -- the right reaction to
--  contention depends on the execution model -- so, like the critical
--  section (§14.4), it is a signature implemented by the adapters
--  (Machine.Blocking.Bus_Claim, ...). One arbiter per bus (D7).
--
--  Status_Kind is the class's Transaction_Status (Machine.I2C or
--  Machine.SPI); a failed claim reports Busy or Timed_Out there.
generic
   type Config is private;                   --  e.g. Machine.I2C.Config
   type Status_Kind is (<>);                 --  the class's Transaction_Status
   with procedure Acquire (Cfg    : Config;
                           Status : in out Status_Kind);
                              --  chained (§7.1): claim the bus, waiting up to
                              --  the arbiter's timeout, and apply Cfg if it
                              --  differs from the active one
   with procedure Try_Acquire (Cfg    : Config;
                               Status : in out Status_Kind);
                              --  never waits: Busy at once if held. The only
                              --  form an ISR may call (rule 3)
   with procedure Release;    --  teardown (§7.1 rules 7/8): no status, never
                              --  skipped, runs with an error pending
package Machine.Generic_Bus_Claim
  with Pure, SPARK_Mode
is end Machine.Generic_Bus_Claim;
