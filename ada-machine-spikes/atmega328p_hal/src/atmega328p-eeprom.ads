--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  ATmega328P.EEPROM -- the 1 KiB data EEPROM. As everywhere in L2 nothing
--  waits: programming a byte takes 3.4 ms, during which Is_Ready is False
--  and neither Read nor Start_Write may be called.
with ATmega328P.Critical_Section;
with ATmega328P_PAC.EEPROM;
with Machine;

package ATmega328P.EEPROM
  with SPARK_Mode
is
   package Regs renames ATmega328P_PAC.EEPROM;

   type Address is range 0 .. 1_023;

   function Is_Ready return Boolean
     with Volatile_Function, Global => (Input => Regs.EECR);

   procedure Read (From : Address; Data : out Machine.Byte)
     with Global => (Input  => Regs.EEDR,
                     Output => (Regs.EEARH, Regs.EEARL, Regs.EECR));

   --  Erase and program one byte. A byte lasts 100_000 times, so compare
   --  before writing. Inline_Always: see ATmega328P.Timer1.Now.
   procedure Start_Write (To : Address; Data : Machine.Byte)
     with Inline_Always,
          Global => (Output => (Regs.EEARH, Regs.EEARL, Regs.EEDR,
                                Critical_Section.State),
                     In_Out => Regs.EECR);
end ATmega328P.EEPROM;
