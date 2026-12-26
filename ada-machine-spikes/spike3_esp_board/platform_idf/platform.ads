--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Platform glue of spike 3, ESP32-C3 variant: ESP-IDF 6.x + FreeRTOS +
--  espidf_gnat_runtime (Jorvik). Twin of ../../spike3_esp/platform_host;
--  selected by this crate's Source_Dirs. See README.md in this crate for the
--  decisions (TODO.md #15 checks 1-3).

package Platform
  with SPARK_Mode
is
   --  Bring-up before SPI2/GDMA are first used:
   --  * enable and reset the SPI2 and GDMA peripheral clocks (ESP-IDF's
   --    startup gates the clocks of peripherals it does not itself use);
   --  * route SCLK/MOSI/MISO to the pins the board uses (IOMUX function);
   --  * set up the SPI2 DMA path (GDMA channel 0 peripheral select, DMA-done
   --    interrupt enable).
   --  Deliberately NOT done: ESP32C3.UART0.Enable. UART0 is the IDF console,
   --  already configured (115200 8N1) by the ROM and the bootloader; the
   --  application only writes its FIFO, see ESP32C3.UART0.Put_Frame.
   procedure Initialize;
end Platform;
