--  SPDX-License-Identifier: Apache-2.0
--
--  A test of common/ on a PC: "tools/hal.py test". The argument is the file
--  with the registers of the sensor, common/bme280_registers.txt.

with Ada.Command_Line;
with Ada.Strings.Fixed;
with Ada.Text_IO;
with HAL; use HAL;
with HAL.Byte_Queue;
with Interfaces;
with Model_Bus;
with Model_Sensors;

procedure Common_Test is
   use type Storage_Element;
   use type Storage_Offset;
   use type Interfaces.Integer_16;

   procedure Check (Good : Boolean; Name : String) is
   begin
      Ada.Text_IO.Put_Line ((if Good then "ok     " else "FAILED ") & Name);
      if not Good then
         Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
      end if;
   end Check;

   procedure Load (Path : String) is
      File : Ada.Text_IO.File_Type;
   begin
      Ada.Text_IO.Open (File, Ada.Text_IO.In_File, Path);
      while not Ada.Text_IO.End_Of_File (File) loop
         declare
            Line    : constant String := Ada.Text_IO.Get_Line (File);
            Count   : constant Natural :=
              (if Line = "" or else Line (Line'First) = '#'
               then 0
               else Ada.Strings.Fixed.Count (Line, " ") + 1);
            Address : Storage_Element := 0;
         begin
            for K in 1 .. Count loop
               declare
                  Value : constant Storage_Element :=
                    Storage_Element'Value
                      ("16#" & Line (3 * K - 2 .. 3 * K - 1) & "#");
               begin
                  if K = 1 then
                     Address := Value;
                  else
                     Model_Bus.Set (Address, Value);
                     Address := Address + 1;
                  end if;
               end;
            end loop;
         end;
      end loop;
      Ada.Text_IO.Close (File);
   end Load;

   procedure Test_Temperature is
      use Model_Sensors.On_I2C;
   begin
      --  The example of the data sheet of the BMP280, which has the same
      --  formula: BST-BMP280-DS001, chapter 3.12
      Check
        (Temperature
           ((Temperature => 519_888, others => <>),
            (T1 => 27_504, T2 => 26_435, T3 => -1_000, others => <>))
         = 2_508,
         "example of the data sheet");
      --  Shifting -1 to the right gives -1, and dividing it gives 0
      Check
        (Temperature
           ((Temperature => 65_536, others => <>),
            (T1 => 27_504, T2 => 26_435, T3 => -1_000, others => <>))
         = -11_962,
         "below zero");
   end Test_Temperature;

   procedure Test_Queue is
      use HAL.Byte_Queue;
      Q      : Queue (3);
      Item   : Storage_Element;
      In_Order : Boolean := True;
   begin
      Check (Is_Empty (Q), "a new queue is empty");
      for Round in Storage_Element range 1 .. 20 loop
         Put (Q, Round);
         Put (Q, Round + 100);
         Get (Q, Item);
         In_Order := In_Order and then Item = Round;
         Get (Q, Item);
         In_Order := In_Order and then Item = Round + 100;
      end loop;
      Check (In_Order and then Is_Empty (Q), "order around the end");
      Put (Q, 1);
      Put (Q, 2);
      Put (Q, 3);
      Check (Is_Full (Q) and then Length (Q) = 3, "a full queue");
   end Test_Queue;

   procedure Test_SPI_Write is
      Status : Bus_Status;
   begin
      Model_Bus.Set (16#F4#, 0);
      Model_Sensors.On_SPI.Start (Status);
      Check
        (Status = Ok
         and then Model_Bus.Value (16#F2#) = 1
         and then Model_Bus.Value (16#F4#) = 2#001_001_01#,
         "writing with SPI");
   end Test_SPI_Write;

begin
   Load (Ada.Command_Line.Argument (1));
   Test_Temperature;
   Test_Queue;
   Model_Sensors.Check_I2C;
   Model_Sensors.Check_SPI;
   Model_Sensors.Check_Nobody;
   Test_SPI_Write;
   Ada.Text_IO.Put_Line ("DONE");
end Common_Test;
