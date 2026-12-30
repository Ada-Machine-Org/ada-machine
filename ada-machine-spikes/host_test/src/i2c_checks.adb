--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with Ada.Text_IO; use Ada.Text_IO;
with Machine;     use Machine;
with Machine.I2C.Generic_Master, Machine.Generic_Clock, Machine.Blocking.I2C;
with Mock_I2C_Port, Ticking_Clock;

package body I2C_Checks
  with SPARK_Mode => Off     --  drives the non-SPARK Mock_I2C_Port double
is
   use Machine.I2C;
   use Mock_I2C_Port;

   package Port is new Machine.I2C.Generic_Master
     (Set_Target        => Mock_I2C_Port.Set_Target,
      Can_Push          => Mock_I2C_Port.Can_Push,
      Push_Write        => Mock_I2C_Port.Push_Write,
      Push_Read_Request => Mock_I2C_Port.Push_Read_Request,
      Can_Pop           => Mock_I2C_Port.Can_Pop,
      Pop               => Mock_I2C_Port.Pop,
      Can_Finish        => Mock_I2C_Port.Can_Finish,
      Finish            => Mock_I2C_Port.Finish);

   package Clock is new Machine.Generic_Clock
     (Ticks            => Ticking_Clock.Ticks,
      Ticks_Per_Second => Ticking_Clock.Ticks_Per_Second,
      Now              => Ticking_Clock.Now);

   package Bus is new Machine.Blocking.I2C (Port => Port, Clock => Clock);

   Absent : constant Address_7_Bit := 16#42#;

   procedure Run (All_Ok : out Boolean) is

      procedure Check (Name : String; Got, Want : Transaction_Status;
                       Also : Boolean := True; Free : Boolean := True)
      is
         Ok : constant Boolean :=
           Got = Want and then Also and then Is_Bus_Free = Free;
      begin
         Put_Line ((if Ok then "PASS  " else "FAIL  ") & "I2C: " & Name
                   & ": " & Got'Image
                   & (if Got = Want then "" else ", want " & Want'Image)
                   & (if Is_Bus_Free then "" else ", bus not free")
                   & (if Also then "" else ", wrong data"));
         All_Ok := All_Ok and then Ok;
      end Check;

      procedure Write (Name : String; To : Address_7_Bit; Length : Positive;
                       Want : Transaction_Status; Written : Natural;
                       Free : Boolean := True)
      is
         Data   : constant Byte_Array (1 .. Length) := (others => 16#A5#);
         Status : Transaction_Status := Ok;
      begin
         Bus.Write (To, Data, 100, Status);
         Check (Name, Status, Want, Bytes_Written = Written, Free);
      end Write;

      procedure Read (Name : String; From : Address_7_Bit; Length : Natural;
                      Want : Transaction_Status; Free : Boolean := True)
      is
         Response : Byte_Array (1 .. Length);
         Status   : Transaction_Status := Ok;
         Right    : Boolean := True;
      begin
         Bus.Write_Read (From, (1 => 16#D0#), Response, 100, Status);
         if Want = Ok then
            for I in Response'Range loop
               Right := Right and then Response (I) = Byte (I);
            end loop;
         end if;
         Check (Name, Status, Want, Right, Free);
      end Read;

   begin
      All_Ok := True;

      Reset;
      Write ("write 1 byte", Device_Address, 1, Ok, 1);
      Reset;
      Write ("write more bytes than the FIFO holds", Device_Address, 9, Ok, 9);
      Reset;
      Read ("read 9 bytes", Device_Address, 9, Ok);

      Reset;
      Read ("command only, nothing to read", Device_Address, 0, Ok);

      --  No command: the transaction starts with the read.
      Reset;
      declare
         Response : Byte_Array (1 .. 6);
         Status   : Transaction_Status := Ok;
      begin
         Bus.Write_Read (Device_Address, (1 .. 0 => 0), Response, 100, Status);
         Check ("read 6 bytes without a command", Status, Ok,
                Response = (1, 2, 3, 4, 5, 6) and then Bytes_Written = 0);
         Bus.Write_Read (Absent, (1 .. 0 => 0), Response, 100, Status);
         Check ("the same, no device", Status, Nack_Address);
      end;

      --  No device: the whole write fits into the FIFO, so the error comes
      --  after the last push.
      Reset;
      Write ("write 1 byte, no device", Absent, 1, Nack_Address, 0);
      Write ("the next write to the device", Device_Address, 1, Ok, 1);
      Reset;
      Write ("write 9 bytes, no device", Absent, 9, Nack_Address, 0);
      Reset;
      Read ("read 1 byte, no device", Absent, 1, Nack_Address);
      Read ("the next read from the device", Device_Address, 1, Ok);
      Reset;
      Read ("read 9 bytes, no device", Absent, 9, Nack_Address);

      for At_Byte in 1 .. 6 loop
         Reset (Nack_On_Byte, At_Byte);
         Write ("write 6 bytes, NACK on byte" & At_Byte'Image,
                Device_Address, 6, Nack_Data, At_Byte - 1);
      end loop;
      Reset (Nack_On_Byte, 1);
      Read ("read, NACK on the command", Device_Address, 3, Nack_Data);
      Reset (Lost_On_Byte, 3);
      Write ("write 3 bytes, arbitration lost on the last", Device_Address, 3,
             Arbitration_Lost, 2);

      Reset (Stuck);
      Write ("write, SCL held low", Device_Address, 1, Timed_Out, 0);
      Reset (Stuck);
      Read ("read, SCL held low", Device_Address, 1, Timed_Out);

      --  A pending error skips the transaction (ARCHITECTURE.md 7.1, rule 1).
      Reset;
      declare
         Status : Transaction_Status := Nack_Data;
      begin
         Bus.Write (Device_Address, (1 => 0), 100, Status);
         Check ("write with an error pending", Status, Nack_Data,
                Bytes_Written = 0);
      end;
   end Run;
end I2C_Checks;
