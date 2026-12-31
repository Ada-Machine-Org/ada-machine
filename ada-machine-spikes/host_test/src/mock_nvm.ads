--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Mock_NVM -- a memory that is written byte by byte, as the EEPROM of an
--  AVR, with what can go wrong: the power fails, bytes wear out.
with Machine; use Machine;
with Machine.NVM.Generic_Byte_Memory;
generic
   type Address is range <>;
package Mock_NVM
  with SPARK_Mode => Off
is
   type Contents is array (Address) of Byte;
   type Marks is array (Address) of Boolean;

   Cells    : Contents := (others => 16#FF#);
   Worn     : Marks := (others => False);     --  keep the value they have
   Mistakes : Natural := 0;                   --  access while busy

   --  From now on, or since the power is back.
   Writes : Natural := 0;

   --  The power fails while the write after the next Left ones is going on.
   --  That byte becomes Torn, and nothing is written from then on. Who is
   --  writing goes on without effect, which leaves the same memory as if it
   --  had stopped there.
   procedure Fail_After (Left : Natural; Torn : Byte);
   function Has_Failed return Boolean;
   procedure Power_Up;

   function Is_Ready return Boolean;
   procedure Read (From : Address; Data : out Byte);
   procedure Start_Write (To : Address; Data : Byte);

   package Memory is new Machine.NVM.Generic_Byte_Memory
     (Address, Is_Ready, Read, Start_Write);
end Mock_NVM;
