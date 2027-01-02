--  SPDX-License-Identifier: Apache-2.0
--
--  The SPI after the hardware has ended its role as controller, which it does if
--  SS is an input and low: Transfer must say so, and Configure must repair it.
--  simavr has no model for SS, so the program clears the bit itself.

with AVR_PAC.SPI;
with Board;
with HAL;
with SPI_Board;

procedure SPI_Errors
  with SPARK_Mode
is
   use type HAL.Bus_Status;
   use type HAL.Storage_Element;

   package Controller renames SPI_Board.Controller;

   procedure Report (Name : String; Good : Boolean);

   procedure Report (Name : String; Good : Boolean) is
   begin
      Board.Output.Put_Line (Name & (if Good then ": good" else ": FAILED"));
   end Report;

   procedure Read_Number (Status : out HAL.Bus_Status);
   --  The number of the sensor, 16#60#: a real transfer, if it is Ok

   procedure Read_Number (Status : out HAL.Bus_Status) is
      Data : HAL.Storage_Array (1 .. 2);
   begin
      SPI_Board.Selected.Set_Low;
      Controller.Transfer ([16#D0#, 0], Data, Status);
      SPI_Board.Selected.Set_High;
      if Status = HAL.Ok and then Data (2) /= 16#60# then
         Status := HAL.No_Acknowledge;
      end if;
   end Read_Number;

   Status : HAL.Bus_Status;
begin
   Board.Console.Configure (Board.Clock, Board.Baud);
   SPI_Board.Selected.Set_High;
   SPI_Board.Selected.Make_Output;
   SPI_Board.MOSI.Make_Output;
   SPI_Board.Clock.Make_Output;
   Controller.Configure (Board.Clock, 1_000_000, HAL.Mode_0);
   Read_Number (Status);
   Report ("controller", Status = HAL.Ok);
   AVR_PAC.SPI.SPCR.MSTR := False;
   Read_Number (Status);
   Report ("no controller", Status = HAL.Bus_Error);
   Controller.Configure (Board.Clock, 1_000_000, HAL.Mode_0);
   Read_Number (Status);
   Report ("after Configure", Status = HAL.Ok);
   Board.Output.Put_Line ("DONE");
end SPI_Errors;
