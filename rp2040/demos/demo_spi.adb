--  SPDX-License-Identifier: Apache-2.0
--
--  SPI0 with a BME280 at GPIO 16 to 19: first the processor moves each byte,
--  then two DMA channels do it, with the same driver for the sensor.

with Ada.Text_IO;
with BME280_Check;
with Board;
with HAL;
with HAL.SPI_Bus;
with HAL.SPI_Registers;
with RP_HAL.Chip;
with RP_HAL.DMA_Channel;
with RP_HAL.Pins;
with RP_HAL.SPI;
with RP_HAL.SPI_DMA;
with RP_PAC.SPI;

procedure Demo_SPI
  with SPARK_Mode
is
   package Controller is new RP_HAL.SPI (RP_PAC.SPI.SPI0);
   package Sender is new RP_HAL.DMA_Channel (3);
   package Receiver is new RP_HAL.DMA_Channel (10);
   package Fast is new RP_HAL.SPI_DMA (RP_PAC.SPI.SPI0, Sender, Receiver);

   Chip_Select : constant RP_HAL.Pins.Pin_Number := 17;

   procedure Select_Device is
   begin
      RP_HAL.Pins.Set (Chip_Select, High => False);
   end Select_Device;

   procedure Release_Device is
   begin
      RP_HAL.Pins.Set (Chip_Select, High => True);
   end Release_Device;

   package Bus is new
     HAL.SPI_Bus (Controller.Transfer, Select_Device, Release_Device);
   package Sensor is new HAL.SPI_Registers (Bus);
   procedure Check is new
     BME280_Check (Sensor.Registers, Board.Output.Put_Line);

   package Fast_Bus is new
     HAL.SPI_Bus (Fast.Transfer, Select_Device, Release_Device);
   package Fast_Sensor is new HAL.SPI_Registers (Fast_Bus);
   procedure Fast_Check is new
     BME280_Check (Fast_Sensor.Registers, Board.Output.Put_Line);

begin
   Board.Start_Console;
   RP_HAL.Pins.Make_Output (Chip_Select, High => True);
   Controller.Configure
     (Clock => RP_HAL.Chip.Clock, Speed => 10_000_000, Mode => HAL.Mode_0);
   Controller.Connect_Pins (RX => 16, SCK => 18, TX => 19);

   Board.Output.Put_Line ("without DMA");
   Check;

   Sender.Configure;
   Receiver.Configure;
   Board.Output.Put_Line ("with DMA");
   Fast_Check;

   Ada.Text_IO.Put_Line ("DONE");
end Demo_SPI;
