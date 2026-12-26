--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  ESP32-C3 IO_MUX, base 0x6000_9000 (DR_REG_IO_MUX_BASE), checked against
--  esp-idf's soc/esp32c3 io_mux_reg.h: IO_MUX_GPIOn_REG = base + 4 + 4*n for
--  GPIO0 .. GPIO21 (GPIO0 +0x04, GPIO21 U0TXD +0x58), MCU_SEL = bits [14:12],
--  FUN_IE = bit 9. Function 1 is GPIO on every pad (PIN_FUNC_GPIO); function
--  2 of GPIO2/6/7 is FSPIQ/FSPICLK/FSPID (the default IOMUX route of GP-SPI2,
--  FUNC_GPIO2_FSPIQ etc.). The reset value of MCU_SEL is 0 (SVD: 0x0B00),
--  which is GPIO only on some pads: on GPIO4..7 (JTAG), 12..17 (SPI flash)
--  and 20/21 (UART0) function 0 is the other peripheral.
with System;
with System.Storage_Elements; use System.Storage_Elements;
with Interfaces; use Interfaces;

package ESP32C3_PAC.IO_MUX
  with Preelaborate, SPARK_Mode
is
   Base : constant System.Address := System'To_Address (16#6000_9000#);

   --  One whole 32-bit register per pad, each at its own word offset, so a
   --  component store is one full-width write (same reasoning as
   --  RP2040_PAC.Pads_Bank0).
   type Pad_Index is range 0 .. 21;
   type Pad_Array is array (Pad_Index) of Unsigned_32
     with Component_Size => 32;
   Pads : Pad_Array
     with Volatile, Async_Readers, Async_Writers,
          Address => Base + 16#04#;

   FUN_IE            : constant := 2#1# * 2**9;    --  input enable
   MCU_SEL_SHIFT     : constant := 12;
   MCU_SEL_MASK      : constant := 16#7#;
   FUNC_GPIO         : constant := 1;   --  GPIO matrix, on every pad
   FUNC_FSPI         : constant := 2;   --  GP-SPI2 on GPIO2/6/7

end ESP32C3_PAC.IO_MUX;
