--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
package body Mock_SHT30
  with SPARK_Mode => Off
is
   use Machine.GPIO;

   --  us since Reset; below 0 for a command long before it.
   type Time is range -10_000 .. 2**31 - 1;

   --  Everything that Reset sets back.
   type Phase_Kind is
     (Idle,                --  not addressed
      Receiving,           --  the master sends
      Acknowledging,       --  we hold SDA low for the ninth clock
      Refusing,            --  we do not
      Sending,
      Hearing);            --  the master's ninth clock
   type Answer is (Nothing, Air, Register);
   type Bytes is array (Byte_Number range 1 .. 6) of Byte;
   type Bit_Count is range 0 .. 8;

   type State is record
      Kind     : Fault := None;
      Fault_At : Byte_Number := 1;
      Now      : Time := 0;

      Master_SDA, Master_SCL : Level := High;
      Sensor_SDA             : Level := High;
      Held_Until             : Time := 0;          --  SCL
      SDA, SCL               : Level := High;      --  the lines
      Low_Time               : Time := 0;

      Phase    : Phase_Kind := Idle;
      Is_First : Boolean := False;                 --  the byte is the header
      Is_Read  : Boolean := False;
      Shift    : Byte := 0;
      Bits     : Bit_Count := 0;
      Written  : Tally := 0;                       --  in this transaction
      Hold_Used : Boolean := False;
      Between  : Boolean := False;                 --  START .. STOP
      Starts, Stops, Total_Written, Total_Sent, Early : Tally := 0;
      Last     : Byte := 0;

      High_Byte, Low_Byte : Byte := 0;             --  of a command
      Command      : Word := 0;
      Command_Time : Time := -10_000;
      Periodic     : Boolean := True;
      Stretch      : Boolean := False;
      Ready_At     : Time := 0;
      Has          : Answer := Nothing;
      Heater       : Boolean := True;
      Refused      : Boolean := False;             --  status bit 1
      Reset_Seen   : Boolean := True;              --  status bit 4
      Out_Data     : Bytes := (others => 0);
      Out_Index    : Byte_Number := 1;
   end record;

   S : State;
   Raw_Temperature, Raw_Humidity : Word := 0;

   procedure Update;

   function Is_Bus_Free return Boolean is
     (S.SDA = High and then S.SCL = High and then not S.Between);
   function Starts return Tally is (S.Starts);
   function Stops return Tally is (S.Stops);
   function Bytes_Written return Tally is (S.Total_Written);
   function Last_Written return Byte is (S.Last);
   function Commands_Too_Early return Tally is (S.Early);
   function Bytes_Sent return Tally is (S.Total_Sent);
   function Last_Command return Word is (S.Command);
   function Is_Heater_On return Boolean is (S.Heater);
   function Elapsed_Us return Microseconds is (Microseconds (S.Now));
   function SCL_Low_Us return Microseconds is
     (Microseconds (S.Low_Time));

   procedure Reset (Kind : Fault := None; Fault_At : Byte_Number := 1) is
      Fresh : State;
   begin
      S := Fresh;
      S.Kind := Kind;
      S.Fault_At := Fault_At;
      if Kind = Hangs_Mid_Byte then
         S.Phase      := Sending;
         S.Between    := True;
         S.Sensor_SDA := Low;
         S.Bits       := 3;
      end if;
      --  The lines as they were before anybody looked: no edges.
      S.SDA := (if Kind in Hangs_Mid_Byte | SDA_Shorted then Low else High);
      S.SCL := (if Kind = SCL_Shorted then Low else High);
   end Reset;

   procedure Set_Air (Temperature, Humidity : Word) is
   begin
      Raw_Temperature := Temperature;
      Raw_Humidity    := Humidity;
   end Set_Air;

   --  The checksum as what it is, the remainder of a division of polynomials;
   --  the initial value FF turns the first eight bits around.
   function Checksum (W : Word) return Byte is
      type Bits_24 is mod 2**24;
      Rest : Bits_24 := Bits_24 (W xor 16#FF00#) * 256;
   begin
      for Place in reverse 8 .. 23 loop
         if (Rest / 2**Place) mod 2 = 1 then
            Rest := Rest xor (16#131# * 2**(Place - 8));
         end if;
      end loop;
      return Byte (Rest);
   end Checksum;
   pragma Assert (Checksum (16#BEEF#) = 16#92#);

   procedure Put (At_Index : Byte_Number; W : Word;
                  Wrong    : Boolean := False) is
   begin
      S.Out_Data (At_Index)     := Byte (W / 256);
      S.Out_Data (At_Index + 1) := Byte (W mod 256);
      S.Out_Data (At_Index + 2) :=
        Checksum (W) xor (if Wrong then 1 else 0);
   end Put;

   procedure Execute (C : Word) is
      Is_Idle : constant Boolean :=
        not S.Periodic and then S.Now >= S.Ready_At;

      procedure Measure_For (Ms : Time; Stretching : Boolean) is
      begin
         S.Refused  := not Is_Idle;
         S.Stretch  := Stretching;
         S.Ready_At := S.Now + Ms * 1_000;
         S.Has      := Air;
      end Measure_For;
   begin
      if S.Now - S.Command_Time < 1_000
        or else (not S.Periodic and then S.Now < S.Ready_At)
      then
         S.Early := S.Early + 1;
      end if;
      S.Command      := C;
      S.Command_Time := S.Now;
      S.Refused      := False;
      case C is
         when 16#2C06# => Measure_For (15, True);
         when 16#2C0D# => Measure_For (6, True);
         when 16#2C10# => Measure_For (4, True);
         when 16#2400# => Measure_For (15, False);
         when 16#240B# => Measure_For (6, False);
         when 16#2416# => Measure_For (4, False);
         when 16#3093# => S.Periodic := False;
         when 16#30A2# =>
            if Is_Idle and then S.Kind /= Reset_Ignored then
               S.Heater     := False;
               S.Reset_Seen := True;
               S.Ready_At   := S.Now + 1_500;
               S.Has        := Nothing;
            else
               S.Refused := True;
            end if;
         when 16#306D# => S.Heater := True;
         when 16#3066# => S.Heater := False;
         when 16#F32D# => S.Has := Register;
         when 16#3041# => S.Reset_Seen := False;
         when others   => S.Refused := True;
      end case;
   end Execute;

   --  Whether the read header is acknowledged; fills Out_Data.
   function Prepare_Answer return Boolean is
   begin
      case S.Has is
         when Nothing => return False;
         when Register =>
            Put (1, (if S.Heater then 16#2000# else 0)
                    + (if S.Reset_Seen then 16#10# else 0)
                    + (if S.Refused then 2 else 0));
         when Air =>
            if S.Kind = Never_Ready then
               S.Ready_At := Time'Last;
            end if;
            if S.Now < S.Ready_At then
               if not S.Stretch then
                  return False;
               end if;
               S.Held_Until := S.Ready_At;
            end if;
            Put (1, Raw_Temperature, S.Kind = Bad_Temperature_CRC);
            Put (4, Raw_Humidity, S.Kind = Bad_Humidity_CRC);
      end case;
      S.Has       := Nothing;                      --  can be read once
      S.Out_Index := 1;
      return True;
   end Prepare_Answer;

   procedure Present_Bit is
      Data : constant Byte :=
        (if S.Out_Index <= 6 then S.Out_Data (S.Out_Index) else 16#FF#);
   begin
      S.Sensor_SDA :=
        (if (Data / 2**Natural (7 - S.Bits)) mod 2 = 1 then High else Low);
   end Present_Bit;

   function Accepts_Byte return Boolean is
   begin
      if S.Is_First then
         S.Is_Read := S.Shift mod 2 = 1;
         return S.Kind /= Absent
           and then S.Shift / 2 = Byte (Device_Address)
           and then (not S.Is_Read or else Prepare_Answer);
      end if;
      if S.Kind = Nack_On_Byte and then S.Written + 1 = S.Fault_At then
         return False;
      end if;
      S.Written       := S.Written + 1;
      S.Total_Written := S.Total_Written + 1;
      S.Last          := S.Shift;
      S.High_Byte     := S.Low_Byte;
      S.Low_Byte      := S.Shift;
      return True;
   end Accepts_Byte;

   procedure Clock_Falls is
   begin
      case S.Phase is
         when Idle      => null;
         when Refusing  => S.Phase := Idle;
         when Receiving =>
            if S.Bits = 8 then
               if Accepts_Byte then
                  S.Phase      := Acknowledging;
                  S.Sensor_SDA := Low;
               else
                  S.Phase := Refusing;
               end if;
            end if;
         when Acknowledging =>
            S.Bits := 0;
            if S.Kind = SCL_Held and then not S.Hold_Used then
               S.Hold_Used  := True;
               S.Held_Until := S.Now + 50_000;
            end if;
            if S.Is_First and then S.Is_Read then
               S.Phase := Sending;
               Present_Bit;
            else
               S.Phase      := Receiving;
               S.Sensor_SDA := High;
            end if;
            S.Is_First := False;
         when Sending =>
            if S.Bits < 8 then
               Present_Bit;
               if S.Kind = SCL_Held_In_Answer and then S.Out_Index = 2
                 and then not S.Hold_Used
               then
                  S.Hold_Used  := True;
                  S.Held_Until := S.Now + 50_000;
               end if;
            else
               S.Total_Sent := S.Total_Sent + 1;
               S.Phase      := Hearing;
               S.Sensor_SDA := High;
            end if;
         when Hearing => null;                     --  see Clock_Rises
      end case;
   end Clock_Falls;

   procedure Clock_Rises is
   begin
      case S.Phase is
         when Receiving =>
            S.Shift := S.Shift * 2 + (if S.SDA = High then 1 else 0);
            S.Bits  := S.Bits + 1;
         when Sending =>
            S.Bits := S.Bits + 1;
         when Hearing =>
            if S.SDA = Low then
               S.Phase     := Sending;
               S.Bits      := 0;
               S.Out_Index := S.Out_Index + 1;
            else
               S.Phase := Idle;
            end if;
         when Idle | Acknowledging | Refusing => null;
      end case;
   end Clock_Rises;

   procedure Start_Or_Stop (Is_Start : Boolean) is
   begin
      S.Bits       := 0;
      S.Sensor_SDA := High;
      if Is_Start then
         S.Starts   := S.Starts + 1;
         S.Between  := True;
         S.Phase    := Receiving;
         S.Is_First := True;
      else
         S.Stops   := S.Stops + 1;
         S.Between := False;
         S.Phase   := Idle;
         if S.Written = 2 and then not S.Is_Read then
            Execute (Word (S.High_Byte) * 256 + Word (S.Low_Byte));
         end if;
      end if;
      S.Written := 0;
   end Start_Or_Stop;

   function Wired_And (A, B : Level) return Level is
     (if A = High and then B = High then High else Low);

   --  Work out the lines, and what the sensor makes of a change.
   procedure Update is
      New_SDA, New_SCL, Old_SCL : Level;
   begin
      loop
         New_SCL :=
           (if S.Kind = SCL_Shorted or else S.Now < S.Held_Until then Low
            else S.Master_SCL);
         New_SDA :=
           (if S.Kind = SDA_Shorted then Low
            else Wired_And (S.Master_SDA, S.Sensor_SDA));
         exit when New_SCL = S.SCL and then New_SDA = S.SDA;
         Old_SCL := S.SCL;
         S.SDA   := New_SDA;
         S.SCL   := New_SCL;
         if Old_SCL /= New_SCL then
            if New_SCL = Low then
               Clock_Falls;
            else
               Clock_Rises;
            end if;
         elsif New_SCL = High then
            Start_Or_Stop (Is_Start => New_SDA = Low);
         end if;
      end loop;
   end Update;

   procedure Set_SDA (To : Level) is
   begin
      S.Master_SDA := To;
      Update;
   end Set_SDA;

   procedure Set_SCL (To : Level) is
   begin
      S.Master_SCL := To;
      Update;
   end Set_SCL;

   function Get_SDA return Level is (S.SDA);
   function Get_SCL return Level is (S.SCL);

   procedure Delay_Us (Us : Microseconds) is
   begin
      for I in 1 .. Us loop
         S.Now := S.Now + 1;
         if S.SCL = Low and then S.Master_SCL = High then
            S.Low_Time := S.Low_Time + 1;
         end if;
         if S.Now = S.Held_Until then
            Update;
         end if;
      end loop;
   end Delay_Us;

   procedure Delay_Ms (Ms : Milliseconds) is
   begin
      Delay_Us (Microseconds (Ms) * 1_000);
   end Delay_Ms;

end Mock_SHT30;
