--  SPDX-License-Identifier: Apache-2.0
--
--  Chapter 2.14: each peripheral is in reset until the program releases it.

package RP_HAL.Resets
  with SPARK_Mode
is
   type Peripheral is
     (DMA, I2C0, I2C1, IO_BANK0, PADS_BANK0, SPI0, SPI1, UART0, UART1);
   --  Only those that have a driver here

   procedure Release (Unit : Peripheral);
   --  The peripheral can be used after this. Changes nothing if it is already
   --  released.

   procedure Restart (Unit : Peripheral);
   --  Puts it into reset first, so that all its registers have their values
   --  after a reset

   --  Both read RESETS.RESET and write it back. So only one task may use this
   --  package, or the program does it before the tasks start. rp_pac has no
   --  objects for the addresses that clear or set single bits: FINDINGS.md

end RP_HAL.Resets;
