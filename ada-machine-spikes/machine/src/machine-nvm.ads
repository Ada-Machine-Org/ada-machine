--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Non-volatile memory class: it keeps its contents without power. The
--  signatures live beneath, one per way of writing:
--
--    Generic_Byte_Memory   any byte can be written by itself, as in the
--                          EEPROM of an AVR
--
--  Flash that is erased by sectors (RP2040, STM32G4, the SPI flash of an
--  ESP) will need a signature of its own: writing a byte there means to erase
--  its neighbours first, which a caller has to plan for. A signature for both
--  could only pretend that this makes no difference.
package Machine.NVM
  with Pure, SPARK_Mode
is
end Machine.NVM;
