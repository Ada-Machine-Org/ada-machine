--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  ATmega328P.Flash -- reading the program memory, and writing it from
--  within: for boot loaders.
--
--  Only code in the boot section can write; elsewhere the instruction does
--  nothing. While a page is erased or programmed (4.5 ms each at most), only
--  code from 16#7000# on can run, and nothing below can be read. So the whole
--  program has to be there, interrupt handlers too.
--
--  Interrupts have to be off, and no write to the EEPROM may be under way.
--
--  Fuses, lock bits and EEPROM are out of reach of this package.
with Interfaces; use Interfaces;
with Machine;
with ATmega328P_PAC.Self_Programming;

package ATmega328P.Flash
  with Preelaborate, SPARK_Mode,
       Abstract_State => (Contents with External => (Async_Readers,
                                                     Async_Writers)),
       Initializes    => Contents
is
   package Regs renames ATmega328P_PAC.Self_Programming;

   Page_Bytes : constant := 128;
   type Address is range 0 .. 32 * 1024 - 1;

   --  Inline_Always, on all that contain assembler: see
   --  ATmega328P.Delays.Spin.
   procedure Read (From : Address; Data : out Machine.Byte)
     with Inline_Always, Global => (Input => Contents);

   --  Writing a page: Erase makes every bit 1, Fill puts one word after the
   --  other into a buffer (its first byte in the low half), and Write makes
   --  0 what is 0 there. Words that were not filled count as all ones, so
   --  Write can also change a few bits of a page that is not erased. After
   --  Erase and Write, nothing can be read until Make_Readable, which also
   --  empties the buffer.
   type Action is (Fill, Erase, Write, Make_Readable);

   --  At_Address: any in the page, or for Fill, in the word. Returns when it
   --  is done.
   procedure Perform (What       : Action;
                      At_Address : Address;
                      Word       : Unsigned_16)
     with Inline_Always,
          Global => (In_Out => Contents, Output => Regs.SPMCSR);

private
   --  What SPM is told. Nothing else reaches SPMCSR.
   for Action use
     (Fill          => Regs.SPMCSR_SPMEN,
      Erase         => Regs.SPMCSR_SPMEN + Regs.SPMCSR_PGERS,
      Write         => Regs.SPMCSR_SPMEN + Regs.SPMCSR_PGWRT,
      Make_Readable => Regs.SPMCSR_SPMEN + Regs.SPMCSR_RWWSRE);
   for Action'Size use 8;
end ATmega328P.Flash;
