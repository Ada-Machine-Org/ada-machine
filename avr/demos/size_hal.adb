--  SPDX-License-Identifier: Apache-2.0
--
--  How much the drivers cost: this program and size_plain.adb do the same. It
--  reads the identification of the sensor, and sends OK if it is right.

with AVR_HAL.I2C;
with Board;
with HAL;

procedure Size_HAL is
   use type HAL.Bus_Status;
   use type HAL.Storage_Element;
   package Controller is new AVR_HAL.I2C;

   Id     : HAL.Storage_Array (1 .. 1);
   Status : HAL.Bus_Status;
begin
   Board.Console.Configure (Board.Clock, Board.Baud);
   Controller.Configure (Board.Clock, 400_000);
   Controller.Write_Read (16#76#, [1 => 16#D0#], Id, Status);
   if Status = HAL.Ok and then Id (1) = 16#60# then
      Board.Console.Write ([1 => Character'Pos ('O'), 2 => Character'Pos ('K')]);
   end if;
   Board.Console.Flush;
end Size_HAL;
