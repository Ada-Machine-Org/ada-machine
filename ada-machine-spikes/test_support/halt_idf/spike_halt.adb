--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  ESP-IDF/FreeRTOS: suspend the calling task forever. The bare-metal RISC-V
--  halt (../halt_riscv: interrupts off + wfi) must not be used under
--  ESP-IDF: with the tick interrupt masked the interrupt watchdog resets the
--  chip after ~300 ms, which would re-run the program and repeat the
--  verdict. A suspended task leaves the scheduler, the idle task and the
--  watchdogs running, so the chip simply stays quiet after the verdict.
with System;

package body Spike_Halt
  with SPARK_Mode => Off
is
   procedure vTaskSuspend (Task_Handle : System.Address)
     with Import, Convention => C, External_Name => "vTaskSuspend";
   --  A null handle suspends the calling task.

   procedure Halt is
   begin
      loop
         vTaskSuspend (System.Null_Address);
      end loop;
   end Halt;
end Spike_Halt;
