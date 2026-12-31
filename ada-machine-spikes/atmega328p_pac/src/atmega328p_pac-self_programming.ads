--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  ATmega328P self-programming -- SPMCSR, data-space address per the
--  datasheet register summary. The bits that write lock bits (BLBSET) and
--  read the signature row are left out: nothing here uses them.
with System;
with Interfaces; use Interfaces;

package ATmega328P_PAC.Self_Programming
  with Preelaborate, SPARK_Mode
is
   SPMCSR : Unsigned_8       --  what the next SPM does; must follow at once
     with Import, Volatile, Async_Readers, Async_Writers,
          Address => System'To_Address (16#57#);

   SPMCSR_SPMEN  : constant := 2#1# * 2**0;  --  enable; 1 while busy
   SPMCSR_PGERS  : constant := 2#1# * 2**1;  --  erase a page
   SPMCSR_PGWRT  : constant := 2#1# * 2**2;  --  write a page
   SPMCSR_RWWSRE : constant := 2#1# * 2**4;  --  make 0 .. 16#6FFF# readable
end ATmega328P_PAC.Self_Programming;
