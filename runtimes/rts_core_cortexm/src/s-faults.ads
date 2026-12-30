--  SPDX-License-Identifier: GPL-3.0-or-later WITH GCC-exception-3.1
--
--  System.Faults: what happens after a fault of the processor or an interrupt
--  without a handler. The console gets one line with the exception number and
--  the address of the instruction; then the program stops (System.Machine_Reset).

package System.Faults is
   pragma Preelaborate;

   type Word is mod 2 ** 32;

   procedure Handle (Exception_Number, PC, LR : Word)
     with Export, Convention => C, External_Name => "__gnat_fault",
          No_Return;
   --  Called by the vector table (vectors.S). PC and LR are those of the
   --  interrupted code, or zero if its stack had overflowed.

end System.Faults;
