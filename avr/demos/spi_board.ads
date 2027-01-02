--  SPDX-License-Identifier: Apache-2.0
--
--  The SPI of an ATmega328P with a BME280, selected by SS

with AVR_HAL.Pin;
with AVR_HAL.SPI;
with AVR_PAC.PORT;
with BME280_Check;
with Board;
with HAL.SPI_Bus;
with HAL.SPI_Registers;

package SPI_Board
  with SPARK_Mode
is
   package Selected is new AVR_HAL.Pin (AVR_PAC.PORT.PORTB, Number => 2);
   package MOSI is new AVR_HAL.Pin (AVR_PAC.PORT.PORTB, Number => 3);
   package Clock is new AVR_HAL.Pin (AVR_PAC.PORT.PORTB, Number => 5);

   package Controller is new AVR_HAL.SPI;
   package Bus is new
     HAL.SPI_Bus
       (Controller.Transfer,
        Select_Device  => Selected.Set_Low,
        Release_Device => Selected.Set_High);

   package Sensor is new HAL.SPI_Registers (Bus);
   procedure Check_Sensor is new
     BME280_Check (Sensor.Registers, Board.Output.Put_Line);
end SPI_Board;
