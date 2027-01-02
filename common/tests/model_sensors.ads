--  SPDX-License-Identifier: Apache-2.0
--
--  The generic units of common/ over the model of a bus. GNATprove looks only
--  into instances, so these are what "tools/hal.py prove common" proves.

with BME280;
with BME280_Check;
with HAL.I2C_Bus;
with HAL.I2C_Registers;
with HAL.SPI_Bus;
with HAL.SPI_Registers;
with HAL.Text;
with Model_Bus;
with Model_Output;

package Model_Sensors
  with SPARK_Mode
is
   package I2C is new
     HAL.I2C_Bus (Model_Bus.Write, Model_Bus.Read, Model_Bus.Write_Read);
   package I2C_Registers is new HAL.I2C_Registers (I2C, Address => 16#76#);
   package Wrong_Address is new HAL.I2C_Registers (I2C, Address => 16#77#);

   package SPI is new
     HAL.SPI_Bus
       (Model_Bus.Transfer,
        Model_Bus.Select_Device,
        Model_Bus.Release_Device);
   package SPI_Registers is new HAL.SPI_Registers (SPI);

   package On_I2C is new BME280 (I2C_Registers.Registers);
   package On_SPI is new BME280 (SPI_Registers.Registers);

   package Text is new HAL.Text (Model_Output.Write);

   procedure Check_I2C is new
     BME280_Check (I2C_Registers.Registers, Text.Put_Line);
   procedure Check_SPI is new
     BME280_Check (SPI_Registers.Registers, Text.Put_Line);
   procedure Check_Nobody is new
     BME280_Check (Wrong_Address.Registers, Text.Put_Line);

end Model_Sensors;
