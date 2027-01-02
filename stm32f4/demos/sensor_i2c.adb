--  SPDX-License-Identifier: Apache-2.0
--
--  The sensor BME280 at I2C1, pins PB8 (SCL) and PB9 (SDA)

with BME280_Check;
with HAL;
with HAL.I2C_Bus;
with HAL.I2C_Registers;
with HAL.Text;
with STM32_HAL.I2C_Controller;
with STM32_HAL.Pin;
with STM32_HAL.Port_A;
with STM32_HAL.Port_B;
with STM32_HAL.Serial;
with STM32_PAC.I2C;
with STM32_PAC.USART;

procedure Sensor_I2C
  with SPARK_Mode
is
   package TX is new STM32_HAL.Pin (STM32_HAL.Port_A.Port, 2);
   package SCL is new STM32_HAL.Pin (STM32_HAL.Port_B.Port, 8);
   package SDA is new STM32_HAL.Pin (STM32_HAL.Port_B.Port, 9);

   package Port is new STM32_HAL.Serial (STM32_PAC.USART.USART2);
   package Output is new HAL.Text (Port.Write);

   package Controller is new STM32_HAL.I2C_Controller (STM32_PAC.I2C.I2C1);
   package Bus is new
     HAL.I2C_Bus (Controller.Write, Controller.Read, Controller.Write_Read);
   package Registers is new HAL.I2C_Registers (Bus, Address => 16#76#);
   procedure Check is new BME280_Check (Registers.Registers, Output.Put_Line);

   APB1 : constant := 42_000_000;
begin
   TX.Configure_Function (7);
   Port.Configure (Clock => APB1, Baud => 115_200);
   SCL.Configure_Function (4, Open_Drain => True, Pull_Up => True);
   SDA.Configure_Function (4, Open_Drain => True, Pull_Up => True);

   Controller.Configure (Clock => APB1, Speed => 400_000);
   Check;
   Output.Put_Line ("DONE");
end Sensor_I2C;
