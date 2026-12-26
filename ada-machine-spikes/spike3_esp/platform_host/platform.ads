--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Platform glue of spike 3, host stand-in variant. The real target has its
--  own twin of this unit in ../../spike3_esp_board/platform_idf (ESP-IDF +
--  espidf_gnat_runtime, TODO.md #15); both are selected by Source_Dirs, the
--  rest of the spike (src/) is shared.
package Platform
  with SPARK_Mode
is
   --  Bring-up the application needs before it first touches SPI2/UART0.
   --  Host: ESP32C3.UART0.Enable (bare-metal view: the ROM bootloader's
   --  state is assumed). Target: see the IDF variant.
   procedure Initialize;
end Platform;
