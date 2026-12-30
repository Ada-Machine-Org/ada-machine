--  SPDX-License-Identifier: GPL-3.0-or-later WITH GCC-exception-3.1
--
--  System.Faults: what happens after an exception of the processor or an
--  interrupt without a handler. The console gets one line; then the program
--  stops (System.Machine_Reset).

package System.Faults is
   pragma Preelaborate;

   type Word is mod 2 ** System.Word_Size;

   procedure Handle (Cause, PC, Value, RA : Word)
     with Export, Convention => C, External_Name => "__gnat_fault",
          No_Return;
   --  Called by the trap table (trap_table.S) with mcause, mepc, mtval and
   --  the return address. The highest bit of Cause is set for an interrupt.
   --  Value is the address of a wrong access, or the wrong instruction.

   procedure Stop_With (Message : String)
     with No_Return;
   --  Writes Message and stops as well. For the start of the kernel, when an
   --  exception could not be raised yet: that needs a running thread.

end System.Faults;
