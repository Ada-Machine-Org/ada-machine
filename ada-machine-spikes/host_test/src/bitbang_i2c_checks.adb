--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with Ada.Text_IO; use Ada.Text_IO;
with Machine;     use Machine;
with Machine.I2C; use Machine.I2C;
with Machine.GPIO.Generic_Digital_Out, Machine.GPIO.Generic_Digital_In;
with Machine.Blocking.Bitbang_I2C, Machine.Blocking.Generic_Delays;
with Mock_SHT30;  use Mock_SHT30;

package body Bitbang_I2C_Checks
  with SPARK_Mode => Off     --  drives the non-SPARK Mock_SHT30
is
   package SDA_Out is new Machine.GPIO.Generic_Digital_Out (Set_SDA);
   package SDA_In  is new Machine.GPIO.Generic_Digital_In (Get_SDA);
   package SCL_Out is new Machine.GPIO.Generic_Digital_Out (Set_SCL);
   package SCL_In  is new Machine.GPIO.Generic_Digital_In (Get_SCL);
   package Wait    is new Machine.Blocking.Generic_Delays (Delay_Us, Delay_Ms);

   package Bus is new Machine.Blocking.Bitbang_I2C
     (SDA_Out, SDA_In, SCL_Out, SCL_In, Wait);

   use type Machine.GPIO.Level;

   Passed : Boolean;

   procedure Check (Name : String; Ok : Boolean; Detail : String := "") is
   begin
      Put_Line ((if Ok then "PASS  " else "FAIL  ") & Name
                & (if Detail = "" then "" else ": " & Detail));
      Passed := Passed and then Ok;
   end Check;

   procedure Check_Bus is

      procedure Expect (Name : String; Got, Want : Transaction_Status;
                        Also : Boolean := True; Free : Boolean := True) is
      begin
         Check ("software I2C: " & Name,
                Got = Want and then Also and then Is_Bus_Free = Free,
                Got'Image & (if Got = Want then "" else ", want " & Want'Image)
                & (if Is_Bus_Free = Free then ""
                   elsif Free then ", bus not free" else ", bus free")
                & (if Also then "" else ", wrong data"));
      end Expect;

      procedure Write (Name : String; To : Address_7_Bit; Length : Natural;
                       Want : Transaction_Status; Written : Tally;
                       Free : Boolean := True;
                       Timeout_Ms : Milliseconds := 10)
      is
         Data   : constant Byte_Array (1 .. Length) := (others => 16#A5#);
         Status : Transaction_Status := Ok;
         Before : constant Tally := Bytes_Written;
      begin
         Bus.Write (To, Data, Timeout_Ms, Status);
         Expect (Name, Status, Want,
                 Bytes_Written - Before = Written
                 and then (Written = 0 or else Last_Written = 16#A5#), Free);
      end Write;

      procedure Read_Register (Name : String; Command_First : Boolean;
                               Want : Transaction_Status;
                               Address : Address_7_Bit := Device_Address;
                               Free : Boolean := True)
      is
         Fetch  : constant Byte_Array := (16#F3#, 16#2D#);
         Data   : Byte_Array (1 .. 3);
         Status : Transaction_Status := Ok;
      begin
         if Command_First then
            Bus.Write (Address, Fetch, 10, Status);
            Bus.Write_Read (Address, (1 .. 0 => 0), Data, 10, Status);
         else
            --  This sensor acts on the STOP, so a repeated START finds
            --  nothing to read.
            Bus.Write_Read (Address, Fetch, Data, 10, Status);
         end if;
         Expect (Name, Status, Want,
                 (if Want = Ok then Data (1 .. 2) = (16#20#, 16#10#)
                                    and then Bytes_Sent = 3
                  else Data = (0, 0, 0)), Free);
      end Read_Register;

      Status : Transaction_Status;
      Began  : Microseconds;
   begin
      Reset;
      Write ("address only", Device_Address, 0, Ok, 0);
      Check ("software I2C: one START and one STOP",
             Starts = 1 and then Stops = 1);
      Write ("write 1 byte", Device_Address, 1, Ok, 1);
      Write ("write 9 bytes", Device_Address, 9, Ok, 9);
      Write ("address only, no device", 16#45#, 0, Nack_Address, 0);
      Write ("write 9 bytes, no device", 16#45#, 9, Nack_Address, 0);
      Write ("the next write to the device", Device_Address, 1, Ok, 1);
      Read_Register ("read without a command", True, Ok);
      Read_Register ("read, no device", True, Nack_Address, 16#45#);
      Reset;
      Read_Register ("repeated START, refused by the sensor", False,
                     Nack_Address);
      Check ("software I2C: that was START, START, STOP",
             Starts = 2 and then Stops = 1);

      for At_Byte in Byte_Number range 1 .. 3 loop
         Reset (Nack_On_Byte, At_Byte);
         Write ("write 3 bytes, NACK on byte" & At_Byte'Image,
                Device_Address, 3, Nack_Data, At_Byte - 1);
      end loop;

      --  10 bits per half period of 5 us: not above 100 kHz.
      Reset;
      Began := Elapsed_Us;
      Write ("write 10 bytes", Device_Address, 10, Ok, 10);
      Check ("software I2C: 99 clocks take at least 990 us",
             Elapsed_Us - Began >= 990,
             Microseconds'Image (Elapsed_Us - Began));

      --  Clock stretching.
      Reset (SCL_Held);
      Write ("SCL held for 50 ms, 60 allowed", Device_Address, 1, Ok, 1,
             Timeout_Ms => 60);
      Reset (SCL_Held);
      Began := Elapsed_Us;
      Write ("SCL held for 50 ms, 20 allowed", Device_Address, 1, Timed_Out,
             0, Free => False, Timeout_Ms => 20);
      Check ("software I2C: that took 20 ms and not much more",
             Elapsed_Us - Began in 20_000 .. 20_500,
             Microseconds'Image (Elapsed_Us - Began));
      Check ("software I2C: the master has let go of both lines",
             Get_SDA = Machine.GPIO.High and then SCL_Low_Us > 0);
      Delay_Ms (40);
      Write ("the next write after SCL came back", Device_Address, 1, Ok, 1);
      Reset (SCL_Held_In_Answer);
      Read_Register ("SCL held after the first byte of the answer", True,
                     Timed_Out, Free => False);
      Delay_Ms (50);
      Write ("the next write after that", Device_Address, 1, Ok, 1);
      Reset (SCL_Shorted);
      Write ("SCL shorted", Device_Address, 1, Timed_Out, 0, Free => False);
      Reset (SCL_Shorted);
      Write ("SCL shorted, no time allowed", Device_Address, 1, Timed_Out, 0,
             Free => False, Timeout_Ms => 0);

      --  A sensor that is in the middle of a byte and holds SDA.
      Reset (Hangs_Mid_Byte);
      Check ("software I2C: the bus is blocked", not Is_Bus_Free);
      Write ("write frees the bus first", Device_Address, 1, Ok, 1);
      Reset (Hangs_Mid_Byte);
      Status := Ok;
      Bus.Recover (10, Status);
      Expect ("Recover", Status, Ok);
      Reset;
      Status := Ok;
      Bus.Recover (10, Status);
      Expect ("Recover on a free bus", Status, Ok, Bytes_Written = 0);
      Write ("write after that", Device_Address, 1, Ok, 1);
      Reset (SDA_Shorted);
      Write ("SDA shorted", Device_Address, 1, Bus_Error, 0, Free => False);
      Status := Ok;
      Bus.Recover (10, Status);
      Expect ("Recover, SDA shorted", Status, Bus_Error, Free => False);

      --  A pending error skips the transaction.
      Reset;
      Status := Nack_Data;
      Bus.Write (Device_Address, (1 => 0), 10, Status);
      Bus.Recover (10, Status);
      Expect ("write with an error pending", Status, Nack_Data, Starts = 0);
   end Check_Bus;

   procedure Run (All_Ok : out Boolean) is
   begin
      Passed := True;
      Check_Bus;
      All_Ok := Passed;
   end Run;
end Bitbang_I2C_Checks;
