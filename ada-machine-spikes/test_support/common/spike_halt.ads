--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Spike_Halt -- "stop here for good" after a test-mode verdict. The spec
--  is shared; the body is picked per target by the project file
--  (test_support/halt_host, halt_cortex_m, halt_avr, halt_riscv, halt_idf,
--  halt_xtensa).
package Spike_Halt
  with SPARK_Mode
is
   --  Park the core for good (bare metal: interrupts off + low-power wait;
   --  halt_idf: suspend the FreeRTOS task, see there); never
   --  returns. Global => null: nothing runs afterwards, so no effect on
   --  the rest of the program is observable.
   procedure Halt
     with No_Return, Global => null;
end Spike_Halt;
