--  SPDX-License-Identifier: Apache-2.0
--
--  Drivers for the SAMD51 and the SAMD21 of Microchip, as a test of the
--  package SAMD_PAC. The files next to this one are for both. What differs
--  between the chips is in atsamd51j19a/ and atsamd21j18a/.
--
--  Registers and algorithms: SAM D5x/E5x data sheet DS60001507N and SAM
--  D21/DA1 data sheet DS40001882. The chapter numbers in the comments are
--  those of the first one.

package SAMD_HAL
  with SPARK_Mode, Pure
is

   Poll_Limit : constant := 1_000_000;
   --  How often a driver reads a flag before it gives up. One turn needs about
   --  6 cycles or more, so this is at least 50 ms at 120 MHz, and a byte at
   --  10 kbit/s needs 1 ms.

end SAMD_HAL;
