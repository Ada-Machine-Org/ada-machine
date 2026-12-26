--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  esp32c3-clocks.ads -- peripheral clock/reset enables the other units
--  assume. esp32c3_pac and the rest of this HAL were written against the ROM
--  bootloader's reset state; a runtime that owns clock gating (ESP-IDF gates
--  the peripherals it does not use itself) leaves SPI2 and the GDMA off, and
--  nothing in them works until they are enabled. Each procedure enables the
--  clock and pulses the peripheral's reset, so the peripheral starts from its
--  reset state whatever ran before.
--
--  Read-modify-write on shared SYSTEM registers, not atomic against other
--  writers of the same register (ESP-IDF's own drivers serialize with a
--  spinlock the application cannot take): call these once during start-up,
--  before the application's tasks run and before anything else enables or
--  disables peripherals.
with ESP32C3_PAC.SYSTEM_CTRL, ESP32C3_PAC.SPI2;

package ESP32C3.Clocks
  with Preelaborate, SPARK_Mode
is

   --  SPI2: SYSTEM clock gate and reset, then the module's own clock gate
   --  (SPI_CLK_GATE: register clock, module clock on, PLL_F80M as source --
   --  the 80 MHz ESP32C3.SPI2.Config.Divisor assumes).
   procedure Enable_SPI2
     with Global => (In_Out => (ESP32C3_PAC.SYSTEM_CTRL.PERIP_CLK_EN0,
                                ESP32C3_PAC.SYSTEM_CTRL.PERIP_RST_EN0),
                     Output => ESP32C3_PAC.SPI2.SPI_CLK_GATE);

   --  GDMA (the DMA block SPI2's transfers ride on): SYSTEM clock gate and
   --  reset.
   procedure Enable_GDMA
     with Global => (In_Out => (ESP32C3_PAC.SYSTEM_CTRL.PERIP_CLK_EN1,
                                ESP32C3_PAC.SYSTEM_CTRL.PERIP_RST_EN1));

end ESP32C3.Clocks;
