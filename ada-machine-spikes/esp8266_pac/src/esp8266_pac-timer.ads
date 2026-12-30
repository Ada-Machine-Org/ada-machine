--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  ESP8266 timer FRC2, base 0x6000_0600: 32 bits, counts up, clocked by the
--  bus (80 MHz) through a divider.
--  Source: TRM appendix 4 (timer registers); SDK timer_register.h.
--
--  FRC1 (offsets 0x00 .. 0x0C, 23 bits, counts down) is not used. The
--  runtimes of Ada Machine use neither of the two: tasking has the
--  processor's CCOUNT and CCOMPARE0.
with System;
with System.Storage_Elements; use System.Storage_Elements;
with Interfaces; use Interfaces;

package ESP8266_PAC.Timer
  with Preelaborate, SPARK_Mode
is
   Base : constant System.Address := System'To_Address (16#6000_0600#);

   FRC2_LOAD : Unsigned_32
     with Import, Volatile, Async_Readers, Async_Writers,
          Volatile_Full_Access, Size => 32, Address => Base + 16#20#;
   FRC2_COUNT : Unsigned_32
     with Import, Volatile, Async_Writers, Effective_Writes => False,
          Volatile_Full_Access, Size => 32, Address => Base + 16#24#;
   FRC2_CTRL : Unsigned_32
     with Import, Volatile, Async_Readers, Async_Writers,
          Volatile_Full_Access, Size => 32, Address => Base + 16#28#;

   FRC2_CTRL_DIV_16 : constant := 2#01# * 2**2;   --  [3:2]: 1, 16, 256, 256
   FRC2_CTRL_ENABLE : constant := 2#1# * 2**7;

end ESP8266_PAC.Timer;
