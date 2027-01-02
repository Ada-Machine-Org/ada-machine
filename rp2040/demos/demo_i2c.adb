--  SPDX-License-Identifier: Apache-2.0
--
--  I2C0 with a BME280 at GPIO 4 and 5, and I2C1 with a memory at GPIO 6 and 7.
--  The memory takes more bytes than the FIFO of the controller has. Then what
--  goes wrong: nobody at an address, and a device that holds the clock low.

with Ada.Text_IO;
with BME280_Check;
with Board;
with HAL; use HAL;
with HAL.I2C_Bus;
with HAL.I2C_Registers;
with RP_HAL.Chip;
with RP_HAL.I2C;
with RP_PAC.I2C;

procedure Demo_I2C
  with SPARK_Mode
is
   use type Storage_Array;
   use type Storage_Element;
   use type Storage_Offset;

   package Sensors is new RP_HAL.I2C (RP_PAC.I2C.I2C0);
   package Memories is new RP_HAL.I2C (RP_PAC.I2C.I2C1);

   package Bus is new
     HAL.I2C_Bus (Sensors.Write, Sensors.Read, Sensors.Write_Read);
   package Sensor is new HAL.I2C_Registers (Bus, Address => 16#76#);
   procedure Check is new
     BME280_Check (Sensor.Registers, Board.Output.Put_Line);

   Memory : constant I2C_Address := 16#50#;
   Nobody : constant I2C_Address := 16#51#;
   Stuck  : constant I2C_Address := 16#42#;

   Sent   : Storage_Array (0 .. 40);
   Place  : constant Storage_Element := 16#20#;
   Back   : Storage_Array (1 .. 40);
   Status : Bus_Status;
begin
   Board.Start_Console;

   Sensors.Configure (Clock => RP_HAL.Chip.Clock, Speed => 100_000);
   Sensors.Connect_Pins (SDA => 4, SCL => 5);
   Check;

   Memories.Configure (Clock => RP_HAL.Chip.Clock, Speed => 400_000);
   Memories.Connect_Pins (SDA => 6, SCL => 7);

   Sent := [for I in Sent'Range => Storage_Element (3 * I + 7)];
   Sent (0) := Place;
   Memories.Write (Memory, Sent, Status);
   Board.Report ("write 40 bytes", Status = Ok);
   Memories.Write_Read (Memory, [1 => Place], Back, Status);
   Board.Report
     ("read them back", Status = Ok and then Back = Sent (1 .. Sent'Last));
   Memories.Write (Memory, [1 => Place], Status);
   Memories.Read (Memory, Back, Status);
   Board.Report
     ("read without writing",
      Status = Ok and then Back = Sent (1 .. Sent'Last));

   Memories.Write (Nobody, Sent, Status);
   Board.Report ("write to nobody", Status = No_Acknowledge);
   Memories.Read (Nobody, Back, Status);
   Board.Report ("read from nobody", Status = No_Acknowledge);

   Memories.Write (Stuck, [1 => 0], Status);
   Board.Report ("clock held low", Status = Timeout);
   Memories.Write_Read (Memory, [1 => Place], Back, Status);
   Board.Report
     ("read after that", Status = Ok and then Back = Sent (1 .. Sent'Last));

   Ada.Text_IO.Put_Line ("DONE");
end Demo_I2C;
