--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  ATmega328P ADC -- only what ATmega328P.Supply touches: the multiplexer,
--  control register A and the result. Data-space addresses per the datasheet
--  register summary.
with System;
with Interfaces; use Interfaces;

package ATmega328P_PAC.ADC
  with Preelaborate, SPARK_Mode
is
   ADCL   : Unsigned_8       --  result, bits 7:0; reading it holds ADCH
     with Import, Volatile, Async_Readers, Async_Writers,
          Address => System'To_Address (16#78#);
   ADCH   : Unsigned_8       --  result, bits 9:8; to be read second
     with Import, Volatile, Async_Readers, Async_Writers,
          Address => System'To_Address (16#79#);
   ADCSRA : Unsigned_8       --  control: ADEN, ADSC, ADPS2:0
     with Import, Volatile, Async_Readers, Async_Writers,
          Address => System'To_Address (16#7A#);
   ADMUX  : Unsigned_8       --  reference REFS1:0, input MUX3:0
     with Import, Volatile, Async_Readers, Async_Writers,
          Address => System'To_Address (16#7C#);

   ADMUX_REFS_AVCC   : constant := 2#01# * 2**6;
   ADMUX_MUX_BANDGAP : constant := 2#1110#;        --  1.1 V
   ADCSRA_ADEN       : constant := 2#1# * 2**7;    --  enable
   ADCSRA_ADSC       : constant := 2#1# * 2**6;    --  start; 1 while busy
   ADCSRA_ADPS_128   : constant := 2#111#;         --  clock: F_CPU / 128
end ATmega328P_PAC.ADC;
