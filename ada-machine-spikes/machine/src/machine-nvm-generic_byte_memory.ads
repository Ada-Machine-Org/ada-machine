--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  The never-waiting L2 data phase of a memory whose bytes can be written
--  one by one. There is no status: such a memory cannot tell that a byte is
--  worn out. Who has to know reads the byte back.
generic
   type Address is range <>;                --  one byte each
   with function  Is_Ready return Boolean;  --  False while a byte is being
                                            --  written, which takes
                                            --  milliseconds. Read and
                                            --  Start_Write only when True,
                                            --  also the first time: a write
                                            --  can outlast a reset
   with procedure Read (From : Address; Data : out Byte);
   with procedure Start_Write (To : Address; Data : Byte);
                                            --  begin to replace this byte;
                                            --  returns at once. If the power
                                            --  fails before Is_Ready, the
                                            --  byte can have any value; the
                                            --  others are as they were. Every
                                            --  write wears the byte, also one
                                            --  that changes nothing
package Machine.NVM.Generic_Byte_Memory
  with Pure, SPARK_Mode
is end Machine.NVM.Generic_Byte_Memory;
