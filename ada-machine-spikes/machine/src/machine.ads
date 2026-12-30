--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Ada Machine: root of the portable contract. Holds only the shared
--  vocabulary; peripheral classes are child packages (Machine.I2C, ...).
package Machine
  with Pure, SPARK_Mode
is
   type Byte is mod 2**8 with Size => 8;
   type Byte_Array is array (Positive range <>) of Byte;

   --  Durations and rates. Own types, not Natural or Positive: those have
   --  16 bits on AVR, where 32.8 s or 33 ms would be the longest wait and
   --  32 kHz the fastest rate (ARCHITECTURE §6.6). 2**31 - 1 is the range
   --  a 32-bit Natural has, so on the other targets nothing changes:
   --  about 24.8 days, 35.8 minutes, 2.1 GHz.
   type Milliseconds is range 0 .. 2 ** 31 - 1;
   type Microseconds is range 0 .. 2 ** 31 - 1;
   type Hertz        is range 1 .. 2 ** 31 - 1;
end Machine;
