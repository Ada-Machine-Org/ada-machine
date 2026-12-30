--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
package body SHT3x.Sensor
  with SPARK_Mode
is
   use Machine.I2C;

   Device   : Device_Address     := At_44;
   Last_Bus : Transaction_Status := Machine.I2C.Ok;

   function Last_Bus_Status return Transaction_Status is (Last_Bus);

   subtype Command is Byte_Array (1 .. 2);
   Break         : constant Command := (16#30#, 16#93#);     --  4.8
   Soft_Reset    : constant Command := (16#30#, 16#A2#);     --  4.9
   Heater_On     : constant Command := (16#30#, 16#6D#);     --  4.10
   Heater_Off    : constant Command := (16#30#, 16#66#);
   Fetch_Status  : constant Command := (16#F3#, 16#2D#);     --  4.11
   Clear         : constant Command := (16#30#, 16#41#);

   --  Table 9.
   function Single_Shot (Precision : Repeatability; Stretching : Boolean)
     return Command
   is (if Stretching then
         (16#2C#, (case Precision is
                      when High   => 16#06#,
                      when Medium => 16#0D#,
                      when Low    => 16#10#))
       else
         (16#24#, (case Precision is
                      when High   => 16#00#,
                      when Medium => 16#0B#,
                      when Low    => 16#16#)));

   --  The longest durations, those of table 5 (below 2.4 V), rounded up.
   function Duration_Ms (Precision : Repeatability) return Milliseconds is
     (case Precision is
         when High   => 16,
         when Medium => 7,
         when Low    => 5);

   --  While the sensor is not to hold SCL. Some controllers need time for
   --  the transfer too: 5 bytes at 100 kHz take 0.5 ms.
   Bus_Timeout_Ms : constant Milliseconds := 10;

   procedure Take (Bus_Status : Transaction_Status;
                   Status     : out Device_Status)
     with Global => (Output => Last_Bus),
          Post   => (Status = Ok) = (Bus_Status = Machine.I2C.Ok)
   is
   begin
      Last_Bus := Bus_Status;
      Status :=
        (case Bus_Status is
            when Machine.I2C.Ok        => Ok,
            when Machine.I2C.Timed_Out => Timed_Out,
            when Machine.I2C.Busy      => Busy,
            when Nack_Address          => Not_Found,
            when Nack_Data             => Command_Refused,
            when Arbitration_Lost | Bus_Error | Other_Error => Bus_Fault);
   end Take;

   --  One command, and the pause before the next.
   procedure Send (C : Command; Status : in out Device_Status)
     with Post => (if Status'Old /= Ok then Status = Status'Old)
   is
      Bus_Status : Transaction_Status := Machine.I2C.Ok;
   begin
      if Status /= Ok then
         return;
      end if;
      Bus.Write (To_Bus (Device), C, Bus_Timeout_Ms, Bus_Status);
      Take (Bus_Status, Status);
      Wait.Delay_Ms (1);
   end Send;

   --  Words of two bytes, each followed by its checksum.
   procedure Fetch (Data       : out Byte_Array;
                    Timeout_Ms : Milliseconds;
                    Status     : in out Device_Status)
     with Pre  => Data'First = 1 and then Data'Last in 3 | 6,
          Post => (if Status'Old /= Ok then Status = Status'Old)
   is
      Nothing    : constant Byte_Array (1 .. 0) := (others => 0);
      Bus_Status : Transaction_Status := Machine.I2C.Ok;
   begin
      Data := (others => 0);
      if Status /= Ok then
         return;
      end if;
      Bus.Write_Read (To_Bus (Device), Nothing, Data, Timeout_Ms, Bus_Status);
      Take (Bus_Status, Status);
      if Status = Not_Found then
         Status := Not_Ready;            --  it has just taken a command
      elsif Status = Ok
        and then (CRC_8 (Data (1), Data (2)) /= Data (3)
                  or else (Data'Last = 6
                           and then CRC_8 (Data (4), Data (5)) /= Data (6)))
      then
         Status := Bad_Checksum;
      end if;
   end Fetch;

   procedure Read_Status (Register : out Status_Register;
                          Status   : in out Device_Status)
   is
      Data : Byte_Array (1 .. 3);
   begin
      Send (Fetch_Status, Status);
      Fetch (Data, Bus_Timeout_Ms, Status);
      Register := (if Status = Ok then To_Status (Data (1), Data (2))
                   else To_Status (0, 0));
   end Read_Status;

   procedure Clear_Status (Status : in out Device_Status) is
   begin
      Send (Clear, Status);
   end Clear_Status;

   procedure Set_Heater (On : Boolean; Status : in out Device_Status) is
   begin
      Send ((if On then Heater_On else Heater_Off), Status);
   end Set_Heater;

   procedure Initialize (Address : Device_Address;
                         Status  : in out Device_Status)
   is
      Register : Status_Register;
   begin
      if Status /= Ok then
         return;
      end if;
      Device := Address;
      Wait.Delay_Ms (2);                 --  power-up, 1.5 ms (table 5)
      Send (Break, Status);              --  a reset needs the idle state
      Send (Soft_Reset, Status);
      Wait.Delay_Ms (1);                 --  1.5 ms in all (table 4)
      Read_Status (Register, Status);
      if Status = Ok
        and then (Register.Command_Refused or else Register.Heater_On)
      then
         Status := Command_Refused;      --  so there was no reset
      end if;
   end Initialize;

   procedure Measure (Result           : out Measurement;
                      Status           : in out Device_Status;
                      Precision        : Repeatability := High;
                      Clock_Stretching : Boolean := False)
   is
      Data : Byte_Array (1 .. 6);
   begin
      Result := No_Measurement;
      Send (Single_Shot (Precision, Clock_Stretching), Status);
      if Status /= Ok then
         return;
      end if;
      if Clock_Stretching then
         Fetch (Data, Bus_Timeout_Ms + Duration_Ms (Precision), Status);
      else
         Wait.Delay_Ms (Duration_Ms (Precision));
         Fetch (Data, Bus_Timeout_Ms, Status);
      end if;
      if Status = Ok then
         Result :=
           (Temperature =>
              To_Celsius (Raw_Value (Data (1)) * 256 + Raw_Value (Data (2))),
            Humidity    =>
              To_Percent_RH (Raw_Value (Data (4)) * 256
                             + Raw_Value (Data (5))));
      end if;
   end Measure;

end SHT3x.Sensor;
