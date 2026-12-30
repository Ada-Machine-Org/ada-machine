--  SPDX-License-Identifier: GPL-3.0-or-later WITH GCC-exception-3.1
--
--  System.BB.MCU_Parameters for a Cortex-M7 with a double-precision FPU

pragma Restrictions (No_Elaboration_Code);

package System.BB.MCU_Parameters is
   pragma Pure;

   Has_FPU : constant Boolean := True;

   Number_Of_Interrupts : constant := 31;
   --  The highest number. RTS_IRQ_COUNT in the family file is one more.
end System.BB.MCU_Parameters;
