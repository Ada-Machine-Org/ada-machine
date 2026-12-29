--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  ATmega328P PORTD -- data-space (memory-mapped I/O) addresses, per the
--  datasheet register summary (PIND 0x29, DDRD 0x2A, PORTD 0x2B, next to
--  PORTB's 0x23..0x25). USART0 lives here: RXD=PD0, TXD=PD1, and XCK0=PD4,
--  the clock output of the USART in master SPI mode (DDRD4 = 1 selects
--  master).
with System;
with Interfaces; use Interfaces;

package ATmega328P_PAC.Port_D
  with Preelaborate, SPARK_Mode
is
   PIND  : Unsigned_8       --  the pins; writing a 1 toggles that bit of PORTD
     with Import, Volatile, Async_Readers, Async_Writers, Effective_Writes,
          Address => System'To_Address (16#29#);
   DDRD  : Unsigned_8
     with Import, Volatile, Async_Readers, Async_Writers,
          Address => System'To_Address (16#2A#);
   PORTD : Unsigned_8
     with Import, Volatile, Async_Readers, Async_Writers,
          Address => System'To_Address (16#2B#);

   PD4_XCK0 : constant := 2#1# * 2**4;   --  bit 4: XCK0
end ATmega328P_PAC.Port_D;
