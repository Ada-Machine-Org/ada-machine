--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  ESP8266: the internal I2C bus to the analogue blocks (PLL, ADC, radio).
--  It has nothing to do with the I2C on pins. Its registers are not
--  documented, but a function in the ROM of the chip writes through them:
--  rom_i2c_writeReg_Mask at 0x4000_730C (SDK ld/esp8266.rom.ld). The ROM is
--  the same in every chip, so this needs no library of Espressif.
--
--  The ADC is block 108, host 2; bit 5 of its register 0 connects the pin
--  TOUT. Source: the example [E] of ESP8266_PAC.SAR_ADC; the other fields
--  are from [P].
with System;
with Interfaces; use Interfaces;

package ESP8266_PAC.Analog_Bus
  with Preelaborate, SPARK_Mode
is
   --  Stands here for all the registers that the ROM uses. The address, that
   --  of host 2, is inferred from host 4 at 0x6000_0D10; nothing in Ada
   --  accesses it.
   Host_2 : Unsigned_32
     with Import, Volatile, Async_Readers, Async_Writers, Volatile_Full_Access,
          Size => 32, Address => System'To_Address (16#6000_0D08#);

   subtype Bit is Unsigned_32 range 0 .. 7;

   --  Bits Msb .. Lsb of a register, and what to write there.
   type Field is record
      Block, Host, Register : Unsigned_32;
      Msb, Lsb              : Bit;
      Value                 : Unsigned_32;
   end record
     with Predicate => Lsb <= Msb;

   --  Writes that field alone; the rest of the register stays. Returns after
   --  the transfer. Calls into the ROM, so not for a program on another
   --  computer.
   procedure Write (F : Field)
     with Global => (In_Out => Host_2), Always_Terminates;

   --  What rom_sar_init in the ROM writes [P].
   SAR_INIT_1    : constant Field := (108, 2, 0, 4, 4, 1);
   SAR_INIT_2    : constant Field := (108, 2, 1, 1, 0, 2);
   --  Block 98, meaning unknown [P].
   SAR_BIAS      : constant Field := (98, 1, 3, 7, 4, 15);
   --  Connects TOUT [E, P].
   SAR_TOUT      : constant Field := (108, 2, 0, 5, 5, 1);

end ESP8266_PAC.Analog_Bus;
