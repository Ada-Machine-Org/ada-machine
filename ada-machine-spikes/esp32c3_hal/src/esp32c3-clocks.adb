--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with ESP32C3_PAC.SYSTEM_CTRL; use ESP32C3_PAC.SYSTEM_CTRL;
with ESP32C3_PAC.SPI2;   use ESP32C3_PAC.SPI2;
with Interfaces;         use Interfaces;

package body ESP32C3.Clocks
  with SPARK_Mode
is

   --  Every volatile register is read alone into a local constant first
   --  (SPARK RM 7.1.3(9)), then written back with the bit changed.

   procedure Enable_SPI2 is
      Clk : constant Unsigned_32 := PERIP_CLK_EN0;
      Rst : constant Unsigned_32 := PERIP_RST_EN0;
   begin
      PERIP_CLK_EN0 := Clk or SPI2_Bit;
      PERIP_RST_EN0 := Rst or SPI2_Bit;               --  assert reset ...
      PERIP_RST_EN0 := Rst and not Unsigned_32 (SPI2_Bit);  --  ... release it
      SPI_CLK_GATE  := SPI_CLK_GATE_CLK_EN or SPI_CLK_GATE_MST_ACTIVE
                       or SPI_CLK_GATE_MST_SEL;
   end Enable_SPI2;

   procedure Enable_GDMA is
      Clk : constant Unsigned_32 := PERIP_CLK_EN1;
      Rst : constant Unsigned_32 := PERIP_RST_EN1;
   begin
      PERIP_CLK_EN1 := Clk or DMA_Bit;
      PERIP_RST_EN1 := Rst or DMA_Bit;
      PERIP_RST_EN1 := Rst and not Unsigned_32 (DMA_Bit);
   end Enable_GDMA;

end ESP32C3.Clocks;
