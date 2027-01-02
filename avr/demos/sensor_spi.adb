--  SPDX-License-Identifier: Apache-2.0
--
--  The BME280 on the SPI

with Board;
with HAL;
with SPI_Board;

procedure Sensor_SPI
  with SPARK_Mode
is
begin
   Board.Console.Configure (Board.Clock, Board.Baud);
   SPI_Board.Selected.Set_High;
   SPI_Board.Selected.Make_Output;
   SPI_Board.MOSI.Make_Output;
   SPI_Board.Clock.Make_Output;
   SPI_Board.Controller.Configure (Board.Clock, 10_000_000, HAL.Mode_0);
   SPI_Board.Check_Sensor;

   --  Slower, and the other mode that the sensor has
   SPI_Board.Controller.Configure (Board.Clock, 1_000_000, HAL.Mode_3);
   SPI_Board.Check_Sensor;
   Board.Output.Put_Line ("DONE");
end Sensor_SPI;
