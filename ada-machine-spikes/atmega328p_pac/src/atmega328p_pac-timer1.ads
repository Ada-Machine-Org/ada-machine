--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  ATmega328P Timer/Counter1 -- the registers ATmega328P.Timer1 uses:
--  free-running 16-bit counting with overflow and compare-A interrupts.
--
--  16-bit registers are declared as their two halves on purpose: the
--  hardware passes the high byte through one shared TEMP register, so a read
--  must take the low byte first and a write the high byte first. With two
--  objects the order is in the source and not left to the compiler. For the
--  same reason no interrupt may come between the two halves.
with System;
with Interfaces; use Interfaces;

package ATmega328P_PAC.Timer1
  with Preelaborate, SPARK_Mode
is
   TIFR1  : Unsigned_8       --  flags; write 1 to clear
     with Import, Volatile, Async_Readers, Async_Writers,
          Address => System'To_Address (16#36#);
   TIMSK1 : Unsigned_8       --  interrupt mask
     with Import, Volatile, Async_Readers, Async_Writers,
          Address => System'To_Address (16#6F#);
   TCCR1A : Unsigned_8       --  mode: WGM11:0, compare outputs
     with Import, Volatile, Async_Readers, Async_Writers,
          Address => System'To_Address (16#80#);
   TCCR1B : Unsigned_8       --  mode: WGM13:2, clock select
     with Import, Volatile, Async_Readers, Async_Writers,
          Address => System'To_Address (16#81#);
   TCNT1L : Unsigned_8
     with Import, Volatile, Async_Readers, Async_Writers,
          Address => System'To_Address (16#84#);
   TCNT1H : Unsigned_8
     with Import, Volatile, Async_Readers, Async_Writers,
          Address => System'To_Address (16#85#);
   OCR1AL : Unsigned_8
     with Import, Volatile, Async_Readers, Async_Writers,
          Address => System'To_Address (16#88#);
   OCR1AH : Unsigned_8
     with Import, Volatile, Async_Readers, Async_Writers,
          Address => System'To_Address (16#89#);

   TCCR1B_CS1_DIV_8 : constant := 2#010#;         --  CS12:0 = 010 -> clk/8
   TIMSK1_TOIE1     : constant := 2#1# * 2**0;    --  overflow interrupt
   TIMSK1_OCIE1A    : constant := 2#1# * 2**1;    --  compare-A interrupt
   TIFR1_TOV1       : constant := 2#1# * 2**0;    --  overflow happened
   TIFR1_OCF1A      : constant := 2#1# * 2**1;    --  compare A matched
end ATmega328P_PAC.Timer1;
