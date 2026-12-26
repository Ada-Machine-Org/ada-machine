--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  ESP32-C3 SYSTEM (clock/reset control), base 0x600C_0000 (the unit is
--  named SYSTEM_CTRL: a package SYSTEM would hide the language's System) --
--  checked against
--  esp-idf's soc/esp32c3 reg_base.h (DR_REG_SYSTEM_BASE) and system_reg.h
--  (SYSTEM_PERIP_CLK_EN0/1_REG, SYSTEM_PERIP_RST_EN0/1_REG at +0x10/+0x14/
--  +0x18/+0x1C; SYSTEM_SPI2_CLK_EN/SYSTEM_SPI2_RST = bit 6 of EN0/RST_EN0,
--  SYSTEM_DMA_CLK_EN/SYSTEM_DMA_RST = bit 6 of EN1/RST_EN1). Curated to the
--  bits esp32c3_hal's Clocks unit drives. After the ROM bootloader's reset
--  state those clocks may be on, but a runtime that owns clock gating
--  (ESP-IDF's startup gates peripherals it does not use) leaves them off, so
--  the HAL enables them itself.
with System;
with System.Storage_Elements; use System.Storage_Elements;
with Interfaces; use Interfaces;

package ESP32C3_PAC.SYSTEM_CTRL
  with Preelaborate, SPARK_Mode
is
   Base : constant System.Address := System'To_Address (16#600C_0000#);

   --  Peripheral clock enables: 1 = clock running.
   PERIP_CLK_EN0 : Unsigned_32
     with Volatile, Async_Readers, Async_Writers,
          Volatile_Full_Access, Size => 32,
          Address => Base + 16#10#;
   PERIP_CLK_EN1 : Unsigned_32
     with Volatile, Async_Readers, Async_Writers,
          Volatile_Full_Access, Size => 32,
          Address => Base + 16#14#;

   --  Peripheral resets: 1 = peripheral held in reset.
   PERIP_RST_EN0 : Unsigned_32
     with Volatile, Async_Readers, Async_Writers,
          Volatile_Full_Access, Size => 32,
          Address => Base + 16#18#;
   PERIP_RST_EN1 : Unsigned_32
     with Volatile, Async_Readers, Async_Writers,
          Volatile_Full_Access, Size => 32,
          Address => Base + 16#1C#;

   SPI2_Bit : constant := 2#1# * 2**6;   --  in CLK_EN0 and RST_EN0
   DMA_Bit  : constant := 2#1# * 2**6;   --  in CLK_EN1 and RST_EN1

end ESP32C3_PAC.SYSTEM_CTRL;
