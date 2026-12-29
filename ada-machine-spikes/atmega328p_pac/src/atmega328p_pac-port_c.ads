--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  ATmega328P PORTC (PC0..PC5, PC6 is RESET) -- data-space addresses, per
--  the datasheet register summary, next to PORTB's and PORTD's.
with System;
with Interfaces; use Interfaces;

package ATmega328P_PAC.Port_C
  with Preelaborate, SPARK_Mode
is
   PINC  : Unsigned_8       --  the pins; writing a 1 toggles that bit of PORTC
     with Import, Volatile, Async_Readers, Async_Writers, Effective_Writes,
          Address => System'To_Address (16#26#);
   DDRC  : Unsigned_8
     with Import, Volatile, Async_Readers, Async_Writers,
          Address => System'To_Address (16#27#);
   PORTC : Unsigned_8
     with Import, Volatile, Async_Readers, Async_Writers,
          Address => System'To_Address (16#28#);
end ATmega328P_PAC.Port_C;
