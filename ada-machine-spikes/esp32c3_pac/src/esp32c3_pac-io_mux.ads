--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  ESP32-C3 IO_MUX, base 0x6000_9000 (DR_REG_IO_MUX_BASE), checked against
--  esp-idf's soc/esp32c3 io_mux_reg.h: IO_MUX_GPIOn_REG = base + 4 + 4*n
--  (GPIO2 +0x0C, GPIO6 +0x1C, GPIO7 +0x20), MCU_SEL = bits [14:12],
--  FUN_IE = bit 9; function 2 of GPIO2/6/7 is FSPIQ/FSPICLK/FSPID (the
--  default IOMUX route of GP-SPI2, FUNC_GPIO2_FSPIQ etc.). Curated to those
--  three pads, the ones the SPI2 spike routes.
with System;
with System.Storage_Elements; use System.Storage_Elements;
with Interfaces; use Interfaces;

package ESP32C3_PAC.IO_MUX
  with Preelaborate, SPARK_Mode
is
   Base : constant System.Address := System'To_Address (16#6000_9000#);

   IO_MUX_GPIO2 : Unsigned_32       --  FSPIQ  = SPI2 MISO
     with Volatile, Async_Readers, Async_Writers,
          Volatile_Full_Access, Size => 32,
          Address => Base + 16#0C#;
   IO_MUX_GPIO6 : Unsigned_32       --  FSPICLK = SPI2 SCLK
     with Volatile, Async_Readers, Async_Writers,
          Volatile_Full_Access, Size => 32,
          Address => Base + 16#1C#;
   IO_MUX_GPIO7 : Unsigned_32       --  FSPID  = SPI2 MOSI
     with Volatile, Async_Readers, Async_Writers,
          Volatile_Full_Access, Size => 32,
          Address => Base + 16#20#;

   FUN_IE            : constant := 2#1# * 2**9;    --  input enable
   MCU_SEL_SHIFT     : constant := 12;
   MCU_SEL_MASK      : constant := 16#7#;
   FUNC_GPIO         : constant := 1;   --  GPIO matrix (the reset state)
   FUNC_FSPI         : constant := 2;   --  GP-SPI2 on GPIO2/6/7

end ESP32C3_PAC.IO_MUX;
