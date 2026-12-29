--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  ATmega328P EEPROM (1 KiB) -- EECR/EEDR/EEAR, data-space addresses per
--  the datasheet register summary.
with System;
with Interfaces; use Interfaces;

package ATmega328P_PAC.EEPROM
  with Preelaborate, SPARK_Mode
is
   EECR  : Unsigned_8        --  control: EEMPE, EEPE, EERE
     with Import, Volatile, Async_Readers, Async_Writers,
          Address => System'To_Address (16#3F#);
   EEDR  : Unsigned_8        --  data
     with Import, Volatile, Async_Readers, Async_Writers,
          Address => System'To_Address (16#40#);
   EEARL : Unsigned_8        --  address, bits 7:0
     with Import, Volatile, Async_Readers, Async_Writers,
          Address => System'To_Address (16#41#);
   EEARH : Unsigned_8        --  address, bits 9:8
     with Import, Volatile, Async_Readers, Async_Writers,
          Address => System'To_Address (16#42#);

   EECR_EERE  : constant := 2#1# * 2**0;   --  read enable
   EECR_EEPE  : constant := 2#1# * 2**1;   --  program enable; 1 while busy
   EECR_EEMPE : constant := 2#1# * 2**2;   --  master program enable
end ATmega328P_PAC.EEPROM;
