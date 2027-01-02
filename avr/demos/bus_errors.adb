--  SPDX-License-Identifier: Apache-2.0
--
--  An EEPROM, and everything that can go wrong on an I2C. sim.c has the devices
--  at 16#50# to 16#54#.

with Board;
with HAL;
with I2C_Board;

procedure Bus_Errors
  with SPARK_Mode
is
   use type HAL.Bus_Status;
   use type HAL.Storage_Array;
   use type HAL.Storage_Element;

   package Bus renames I2C_Board.Controller;

   Page   : constant HAL.Storage_Array :=
     [1 => 16#18#,
      --  The place in the EEPROM
      2 => 1,
      3 => 2,
      4 => 4,
      5 => 8,
      6 => 16,
      7 => 32,
      8 => 64,
      9 => 128];
   Back   : HAL.Storage_Array (1 .. 8);
   Status : HAL.Bus_Status;
   Again  : HAL.Bus_Status;

   procedure Show (Name : String; Status : HAL.Bus_Status);

   procedure Show (Name : String; Status : HAL.Bus_Status) is
   begin
      Board.Output.Put_Line
        (Name
         & (case Status is
              when HAL.Ok => "ok",
              when HAL.No_Acknowledge => "no acknowledge",
              when HAL.Arbitration_Lost => "arbitration lost",
              when HAL.Bus_Error => "bus error",
              when HAL.Timeout => "timeout"));
   end Show;
begin
   Board.Console.Configure (Board.Clock, Board.Baud);
   Bus.Configure (Board.Clock, 100_000);

   Bus.Write (16#50#, Page, Status);
   Bus.Write (16#50#, [1 => 16#18#], Again);
   Show ("write a page: ", Status);
   Show ("at once again: ", Again);
   --  The EEPROM does not answer before it has stored the page
   for Poll in 1 .. 200 loop
      Bus.Write (16#50#, [1 => 16#18#], Status);
      exit when Status = HAL.Ok;
   end loop;
   Show ("later: ", Status);
   Bus.Read (16#50#, Back, Status);
   Show
     ((if Back = Page (2 .. 9) then "the same bytes: " else "FAILED: "),
      Status);
   Bus.Write_Read (16#50#, [1 => 16#1F#], Back (1 .. 1), Status);
   Show
     ((if Back (1) = 128 then "the last one: " else "FAILED: "), Status);

   Bus.Write (16#51#, Page, Status);
   Show ("a byte is refused: ", Status);
   Bus.Read (16#52#, Back, Status);
   Show ("the clock is held: ", Status);
   Bus.Write (16#53#, Page, Status);
   Show ("another controller: ", Status);
   Bus.Write (16#54#, Page, Status);
   Show ("a disturbance: ", Status);

   --  After all that, the bus still works
   I2C_Board.Check_Sensor;
   Board.Output.Put_Line ("DONE");
end Bus_Errors;
