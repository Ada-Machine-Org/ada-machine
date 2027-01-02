--  SPDX-License-Identifier: Apache-2.0
--
--  The BME280 on the I2C

with Board;
with I2C_Board;

procedure Sensor_I2C
  with SPARK_Mode
is
begin
   Board.Console.Configure (Board.Clock, Board.Baud);
   I2C_Board.Controller.Configure (Board.Clock, 400_000);
   I2C_Board.Check_Sensor;
   I2C_Board.Check_Nobody;
   Board.Output.Put_Line ("DONE");
end Sensor_I2C;
