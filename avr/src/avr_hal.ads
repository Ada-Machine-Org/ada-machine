--  SPDX-License-Identifier: Apache-2.0
--
--  What the drivers for the AVR share

with HAL;
with Interfaces;

package AVR_HAL
  with SPARK_Mode, Pure
is

   subtype Clock_Hertz is HAL.Positive_Hertz range 1 .. 20_000_000;
   --  The clock of the processor and the peripherals. The fastest ATmega and
   --  ATtiny have 20 MHz.

   subtype Poll_Count is Interfaces.Unsigned_16 range 1 .. 65_535;
   --  How often a driver reads a flag before it gives up. One time takes at
   --  least 7 cycles of the processor, so 65_535 times are more than 20 ms
   --  even with 20 MHz.

end AVR_HAL;
