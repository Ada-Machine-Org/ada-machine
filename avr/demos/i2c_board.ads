--  SPDX-License-Identifier: Apache-2.0
--
--  The I2C with its devices: a BME280, and nobody at a wrong address

with AVR_HAL.I2C;
with BME280_Check;
with Board;
with HAL.I2C_Bus;
with HAL.I2C_Registers;

package I2C_Board
  with SPARK_Mode
is
   package Controller is new AVR_HAL.I2C;
   package Bus is new
     HAL.I2C_Bus (Controller.Write, Controller.Read, Controller.Write_Read);

   package Sensor is new HAL.I2C_Registers (Bus, Address => 16#76#);
   procedure Check_Sensor is new
     BME280_Check (Sensor.Registers, Board.Output.Put_Line);

   package Nobody is new HAL.I2C_Registers (Bus, Address => 16#77#);
   procedure Check_Nobody is new
     BME280_Check (Nobody.Registers, Board.Output.Put_Line);
end I2C_Board;
