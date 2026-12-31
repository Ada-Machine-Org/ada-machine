--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  ATmega328P watchdog timer and reset flags -- WDTCSR and MCUSR, data-space
--  addresses per the datasheet register summary.
with System;
with Interfaces; use Interfaces;

package ATmega328P_PAC.Watchdog
  with Preelaborate, SPARK_Mode
is
   MCUSR  : Unsigned_8       --  why the processor was reset; flags add up
     with Import, Volatile, Async_Readers, Async_Writers,
          Address => System'To_Address (16#54#);
   WDTCSR : Unsigned_8       --  control; WDE and WDP only in a timed sequence
     with Import, Volatile, Async_Readers, Async_Writers,
          Address => System'To_Address (16#60#);

   MCUSR_PORF  : constant := 2#1# * 2**0;  --  power-on
   MCUSR_EXTRF : constant := 2#1# * 2**1;  --  the RESET pin
   MCUSR_BORF  : constant := 2#1# * 2**2;  --  brown-out
   MCUSR_WDRF  : constant := 2#1# * 2**3;  --  watchdog; while 1, so is WDE

   WDTCSR_WDP  : constant := 2#1# * 2**0;  --  time-out, bits 2:0
   WDTCSR_WDE  : constant := 2#1# * 2**3;  --  reset at the time-out
   WDTCSR_WDCE : constant := 2#1# * 2**4;  --  change enable, for 4 cycles
   WDTCSR_WDP3 : constant := 2#1# * 2**5;  --  time-out, bit 3
end ATmega328P_PAC.Watchdog;
