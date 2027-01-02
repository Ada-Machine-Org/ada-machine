--  SPDX-License-Identifier: Apache-2.0
--
--  The sensor BME280 at SPI1, pins PA5 (SCK), PA6 (MISO) and PA7 (MOSI). PA4
--  selects it.

with BME280_Check;
with HAL;
with HAL.SPI_Bus;
with HAL.SPI_Registers;
with HAL.Text;
with STM32_HAL.Pin;
with STM32_HAL.Port_A;
with STM32_HAL.Serial;
with STM32_HAL.SPI_Controller;
with STM32_HAL.SPI_Registers;
with STM32_PAC.USART;

procedure Sensor_SPI
  with SPARK_Mode
is
   package TX is new STM32_HAL.Pin (STM32_HAL.Port_A.Port, 2);
   package Chip_Select is new STM32_HAL.Pin (STM32_HAL.Port_A.Port, 4);
   package SCK is new STM32_HAL.Pin (STM32_HAL.Port_A.Port, 5);
   package MISO is new STM32_HAL.Pin (STM32_HAL.Port_A.Port, 6);
   package MOSI is new STM32_HAL.Pin (STM32_HAL.Port_A.Port, 7);

   package Port is new STM32_HAL.Serial (STM32_PAC.USART.USART2);
   package Output is new HAL.Text (Port.Write);

   package Controller is new
     STM32_HAL.SPI_Controller (STM32_HAL.SPI_Registers.SPI1);
   package Bus is new
     HAL.SPI_Bus
       (Controller.Transfer, Chip_Select.Set_Low, Chip_Select.Set_High);
   package Registers is new HAL.SPI_Registers (Bus);
   procedure Check is new BME280_Check (Registers.Registers, Output.Put_Line);
begin
   TX.Configure_Function (7);
   Port.Configure (Clock => 42_000_000, Baud => 115_200);
   Chip_Select.Configure_Output (High => True);
   SCK.Configure_Function (5);
   MISO.Configure_Function (5);
   MOSI.Configure_Function (5);

   --  The BME280 knows up to 10 MHz, and modes 0 and 3. APB2 has 84 MHz, so
   --  this gives 5.25 MHz
   Controller.Configure
     (Clock => 84_000_000, Speed => 10_000_000, Mode => HAL.Mode_0);
   Check;
   Controller.Configure
     (Clock => 84_000_000, Speed => 1_000_000, Mode => HAL.Mode_3);
   Check;
   Output.Put_Line ("DONE");
end Sensor_SPI;
