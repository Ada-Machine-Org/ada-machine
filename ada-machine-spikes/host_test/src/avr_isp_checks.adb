--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with Ada.Text_IO; use Ada.Text_IO;
with Machine;     use Machine;
with Machine.GPIO;
with Machine.UART.Generic_Port;
with AVR_ISP.STK500;
with Isp_Rig;     use Isp_Rig;

package body Avr_Isp_Checks
  with SPARK_Mode => Off     --  drives the non-SPARK Mock_ATmega328P
is
   use AVR_ISP;
   use type Chip.Stage, Mock.Ticks;

   subtype Setting is Mock.Setting;

   Passed : Boolean;

   procedure Check (Name : String; Ok : Boolean; Detail : String := "") is
   begin
      Put_Line ((if Ok then "PASS  " else "FAIL  ") & Name
                & (if Ok or else Detail = "" then "" else ": " & Detail));
      Passed := Passed and then Ok;
   end Check;

   --  A page full of what would be dangerous as an instruction
   function Evil_Data return Page_Data is
      Pattern : constant Byte_Array (1 .. 8) :=
        (16#AC#, 16#E0#, 16#56#, 16#70#, 16#4C#, 16#AC#, 16#A0#, 0);
      Data    : Page_Data;
   begin
      for K in Data'Range loop
         Data (K) := Pattern ((K - 1) mod 8 + 1);
      end loop;
      return Data;
   end Evil_Data;
   Evil : constant Page_Data := Evil_Data;

   function Holds (Page : Page_Number; Data : Page_Data) return Boolean is
     (for all K in Data'Range =>
        Mock.Flash (Natural (Page) * Page_Bytes + K - 1) = Data (K));

   procedure Expect (Name : String; Got, Want : Outcome;
                     Also : Boolean := True; Offences : Natural := 0) is
   begin
      Check ("AVR ISP: " & Name,
             Got = Want and then Also and then Mock.Offences = Offences
             and then Mock.Are_Lines_Free = (Chip.Now = Chip.Closed),
             Got'Image & ", want " & Want'Image
             & (if Also then "" else ", more is wrong")
             & ", offences" & Mock.Offences'Image
             & ", lines " & (if Mock.Are_Lines_Free then "free" else "taken")
             & ", " & Chip.Now'Image);
   end Expect;

   procedure Insert_And_Open (S : Setting; Status : out Outcome) is
   begin
      Chip.Close;
      Mock.Insert (S);
      Status := Ok;
      Chip.Open (Status);
   end Insert_And_Open;

   ------------
   -- Target --
   ------------

   procedure Check_Opening is
      Status : Outcome;

      procedure Try (Name : String; S : Setting; Want : Outcome;
                     Clock : Microseconds := 5) is
      begin
         Insert_And_Open (S, Status);
         Expect (Name, Status, Want,
                 (if Want = Ok
                  then Chip.Half_Clock = Clock
                       and then (for all K in Signature_Index =>
                                   Chip.Chip (K)
                                   = S.Signature (Natural (K)))
                  else Chip.Now = Chip.Closed));
      end Try;
   begin
      Try ("opens at 16 MHz", (others => <>), Ok);
      Try ("opens at 1 MHz", (CPU_Hz => 1_000_000, others => <>), Ok);
      Try ("128 kHz: slower clock", (CPU_Hz => 128_000, others => <>), Ok, 25);
      Try ("16 kHz: slowest clock", (CPU_Hz => 16_000, others => <>), Ok, 150);
      Try ("4 kHz: gives up", (CPU_Hz => 4_000, others => <>), No_Target);
      Try ("capacitor at RESET", (Rise_Us => 6_000, others => <>), Ok);
      Try ("the third pulse works", (Deaf_Starts => 2, others => <>), Ok);
      Try ("RESET shorted", (Reset_Shorted => True, others => <>),
           Reset_Stays_Low);
      Try ("no target", (Is_There => False, others => <>), No_Target);
      Try ("MISO tied to MOSI",
           (Is_There => False, Is_MISO_Tied => True, others => <>), No_Target);
      Try ("chip without echo", (Is_Echoing => False, others => <>), Ok);
      Try ("another chip opens",
           (Signature => (16#1E#, 16#94#, 16#06#), others => <>), Ok);

      Insert_And_Open ((others => <>), Status);
      Chip.Close;
      Expect ("close lets go", Status, Ok, Mock.Are_Lines_Free);
      declare
         Value : Byte;
      begin
         Status := Ok;
         Chip.Read ((Op => Read_Lock_Bits), Value, Status);
         Expect ("nothing without programming mode", Status, Not_Open);
      end;
   end Check_Opening;

   procedure Check_Reading is
      Status : Outcome;
      Value  : Byte;
      Data   : Byte_Array (1 .. 256);
      Good   : Boolean;
   begin
      Insert_And_Open ((Low_Fuse => 16#D7#, High_Fuse => 16#DE#,
                        Extended_Fuse => 16#FD#, Lock_Bits => 16#EF#,
                        others => <>), Status);
      Chip.Read ((Op => Read_Low_Fuse), Value, Status);
      Good := Value = 16#D7#;
      Chip.Read ((Op => Read_High_Fuse), Value, Status);
      Good := Good and then Value = 16#DE#;
      Chip.Read ((Op => Read_Extended_Fuse), Value, Status);
      Good := Good and then Value = 16#FD#;
      Chip.Read ((Op => Read_Lock_Bits), Value, Status);
      Good := Good and then Value = 16#EF#;
      Chip.Read ((Op => Read_Calibration), Value, Status);
      Good := Good and then Value = 16#7B#;
      Expect ("fuses, lock bits, calibration", Status, Ok, Good);

      for Block in 0 .. 127 loop
         Chip.Read_Flash (Word_Address (Block * 128), Data, Status);
         Good := Good and then
           (for all K in Data'Range =>
              Data (K) = Mock.Flash (Block * 256 + K - 1));
      end loop;
      Expect ("whole flash", Status, Ok, Good);
      Chip.Read_Flash (Word_Address'Last, Data (1 .. 2), Status);
      Chip.Read_Flash (3, Data (3 .. 3), Status);
      Expect ("last word, single byte", Status, Ok,
              Data (1) = Mock.Flash (32_766)
              and then Data (2) = Mock.Flash (32_767)
              and then Data (3) = Mock.Flash (6));
      for Block in 0 .. 3 loop
         Chip.Read_EEPROM (EEPROM_Address (Block * 256), Data, Status);
         Good := Good and then
           (for all K in Data'Range =>
              Data (K) = Mock.EEPROM (Block * 256 + K - 1));
      end loop;
      Expect ("whole EEPROM", Status, Ok, Good);
      Status := Still_Busy;
      Chip.Read_EEPROM (0, Data, Status);
      Expect ("chained", Status, Still_Busy, (for all B of Data => B = 0));
   end Check_Reading;

   procedure Check_Writing is
      Status : Outcome;
   begin
      Insert_And_Open ((others => <>), Status);
      Chip.Write_Page (3, Evil, Status);
      Expect ("no write before an erase", Status, Not_Erased,
              Mock.Page_Writes = 0 and then Chip.Now = Chip.Open);

      Status := Ok;
      Chip.Erase (Status);
      Expect ("erase", Status, Ok,
              Mock.Erasures = 1 and then Chip.Now = Chip.Blank
              and then Mock.Flash (0) = 16#FF#
              and then Mock.Flash (32_767) = 16#FF#
              and then Mock.EEPROM (5) = 16#FF#);
      Chip.Write_Page (3, Evil, Status);
      Chip.Write_Page (255, Evil, Status);
      Chip.Write_Page (0, Evil, Status);
      Expect ("write", Status, Ok,
              Mock.Page_Writes = 3 and then Holds (3, Evil)
              and then Holds (255, Evil) and then Holds (0, Evil)
              and then Mock.Flash (128) = 16#FF#
              and then Mock.Flash (4 * 128) = 16#FF#);
      Chip.Write_Page (0, Evil, Status);
      Expect ("no page twice", Status, Already_Written,
              Mock.Page_Writes = 3 and then Chip.Now = Chip.Blank);

      Status := Ok;
      Chip.Open (Status);
      Chip.Write_Page (7, Evil, Status);
      Expect ("no write in the next session", Status, Not_Erased,
              Mock.Page_Writes = 3);
      Status := Ok;
      Chip.Erase (Status);
      Chip.Write_Page (0, Evil, Status);
      Expect ("again after another erase", Status, Ok,
              Mock.Erasures = 2 and then Holds (0, Evil));

      Insert_And_Open ((Signature => (16#1E#, 16#95#, 16#14#),
                        High_Fuse => 16#D1#, others => <>), Status);
      Chip.Erase (Status);
      Chip.Write_Page (1, Evil, Status);
      Expect ("ATmega328, EEPROM kept by its fuse", Status, Ok,
              Holds (1, Evil) and then Mock.EEPROM (5) /= 16#FF#);

      Insert_And_Open ((Signature => (16#1E#, 16#95#, 16#16#),
                        others => <>), Status);
      Chip.Erase (Status);
      Expect ("no erase of another chip", Status, Other_Chip,
              Mock.Erasures = 0 and then Chip.Now = Chip.Open);
      Status := Ok;
      Chip.Write_Page (0, Evil, Status);
      Expect ("no write to another chip", Status, Not_Erased,
              Mock.Page_Writes = 0);

      Insert_And_Open ((Lock_Bits => 16#FC#, others => <>), Status);
      Chip.Erase (Status);
      Chip.Write_Page (0, Evil, Status);
      Expect ("erase removes the lock bits", Status, Ok,
              Holds (0, Evil) and then Mock.Lock_Bits = 16#FF#);
      Insert_And_Open ((Lock_Bits => 16#FC#, Stays_Locked => True,
                        others => <>), Status);
      Chip.Erase (Status);
      Expect ("lock bits that stay", Status, Still_Locked,
              Chip.Now = Chip.Closed);
      Insert_And_Open ((Stays_Busy => True, others => <>), Status);
      Chip.Erase (Status);
      Expect ("an erase that never ends", Status, Still_Busy,
              Chip.Now = Chip.Closed);
      Insert_And_Open ((CPU_Hz => 128_000, others => <>), Status);
      Chip.Erase (Status);
      Chip.Write_Page (9, Evil, Status);
      Expect ("write at 128 kHz", Status, Ok, Holds (9, Evil));
      Insert_And_Open ((Is_Echoing => False, others => <>), Status);
      Chip.Erase (Status);
      Chip.Write_Page (9, Evil, Status);
      Expect ("write without echo", Status, Ok, Holds (9, Evil));
   end Check_Writing;

   --  The chip goes away, or loses count of the bits, at every possible
   --  instruction of a session: never a success, never a wrong instruction
   --  that changes something it should not, and the lines are free.
   procedure Check_Disturbances is
      Status : Outcome;
      Data   : Byte_Array (1 .. 8);
      --  Session: enabling 1, signature 7, then see below.

      procedure Try (S : Setting; Good : in out Boolean) is
      begin
         Insert_And_Open (S, Status);
         Chip.Read_Flash (0, Data, Status);
         Chip.Erase (Status);
         Chip.Write_Page (0, Evil, Status);
         if Status = Ok or else Chip.Now /= Chip.Closed
           or else not Mock.Are_Lines_Free
           or else Mock.Count (Mock.Wrote_Fuse_Or_Lock) /= 0
           or else Mock.Count (Mock.Wrote_EEPROM) /= 0
         then
            if Good then
               Put_Line ("  first at" & S.Lost_After'Image
                         & S.Slips_After'Image & ": " & Status'Image);
            end if;
            Good := False;
         end if;
      end Try;

      Lost_Ok, Slip_Ok, Mute_Ok : Boolean := True;
      Whole : Natural;
   begin
      --  How many instructions does the session have?
      Insert_And_Open ((others => <>), Status);
      Chip.Read_Flash (0, Data, Status);
      Chip.Erase (Status);
      Chip.Write_Page (0, Evil, Status);
      Whole := Mock.Instructions_Seen;
      Expect ("a session without a disturbance", Status, Ok,
              Whole in 150 .. 200);

      for N in 1 .. Whole - 1 loop
         Try ((Lost_After => N, others => <>), Lost_Ok);
      end loop;
      Check ("AVR ISP: target lost after any instruction", Lost_Ok);
      for N in 7 .. Whole - 2 loop           --  before that, Open tries again
         Try ((Slips_After => N, others => <>), Slip_Ok);
      end loop;
      Check ("AVR ISP: an extra clock edge after any instruction", Slip_Ok);

      --  A chip that does not echo. After the loss, MISO is high or low.
      for Idle in Machine.GPIO.Level loop
         for N in 1 .. Whole - 1 loop
            Try ((Lost_After => N, Is_Echoing => False, Idle_MISO => Idle,
                  others => <>), Mute_Ok);
         end loop;
         for N in 8 .. Data'Length + 9 loop
            Insert_And_Open ((Lost_After => N, Is_Echoing => False,
                              Idle_MISO => Idle, others => <>), Status);
            Chip.Read_Flash (0, Data, Status);
            Mute_Ok := Mute_Ok and then Status = Target_Lost;
            Insert_And_Open ((Lost_After => N, Is_Echoing => False,
                              Idle_MISO => Idle, others => <>), Status);
            Chip.Read_EEPROM (0, Data, Status);
            Mute_Ok := Mute_Ok and then Status = Target_Lost;
         end loop;
      end loop;
      Check ("AVR ISP: the same without echo, target lost", Mute_Ok);
   end Check_Disturbances;

   procedure Check_Parse is
      Accepted : Natural := 0;
      Harmful  : Natural := 0;
      Edges    : constant array (1 .. 6) of Byte := (0, 1, 2, 3, 16#80#, 255);
   begin
      for A in Byte loop
         for B in Byte loop
            for C of Edges loop
               for D of Edges loop
                  if Parse ((A, B, C, D)).Is_Recognised then
                     Accepted := Accepted + 1;
                     if A not in 16#20# | 16#28# | 16#30# | 16#38# | 16#50#
                                 | 16#58# | 16#A0# | 16#F0#
                     then
                        Harmful := Harmful + 1;
                     end if;
                  end if;
               end loop;
            end loop;
         end loop;
      end loop;
      --  Flash 2 * 64 * 6, EEPROM 4 * 6, signature 3, and six single ones
      Check ("AVR ISP: 2.4 million instructions from outside",
             Harmful = 0 and then Accepted = 768 + 24 + 3 + 6,
             Accepted'Image & Harmful'Image);
   end Check_Parse;

   ------------
   -- STK500 --
   ------------

   package Line is
      type Frame is mod 2**8;
      procedure To_Programmer (Data : Byte_Array);
      procedure Break_At (Position : Natural);     --  a line error there
      function Answer return Byte_Array;           --  and forget it
      function Is_Tx_Ready return Boolean;
      procedure Put_Frame (Data : Frame);
      function Is_Rx_Ready return Boolean;
      procedure Get_Frame (Data   : out Frame;
                           Status : in out Machine.UART.Line_Status);
      Is_Blocked : Boolean := False;
   end Line;

   package body Line is
      use type Machine.UART.Line_Status;
      In_Data, Out_Data : Byte_Array (1 .. 30_000);
      In_First          : Positive := 1;
      In_Last, Out_Last : Natural := 0;
      Error_At          : Natural := 0;

      procedure To_Programmer (Data : Byte_Array) is
      begin
         In_First := 1;
         In_Last  := Data'Length;
         In_Data (1 .. In_Last) := Data;
         Error_At := 0;
      end To_Programmer;

      procedure Break_At (Position : Natural) is
      begin
         Error_At := Position;
      end Break_At;

      function Answer return Byte_Array is
         Result : constant Byte_Array := Out_Data (1 .. Out_Last);
      begin
         Out_Last := 0;
         return Result;
      end Answer;

      function Is_Tx_Ready return Boolean is (not Is_Blocked);

      procedure Put_Frame (Data : Frame) is
      begin
         Out_Last := Out_Last + 1;
         Out_Data (Out_Last) := Byte (Data);
      end Put_Frame;

      function Is_Rx_Ready return Boolean is (In_First <= In_Last);

      procedure Get_Frame (Data   : out Frame;
                           Status : in out Machine.UART.Line_Status) is
      begin
         Data := 0;
         if Status /= Machine.UART.Ok then
            return;
         elsif In_First = Error_At then
            Error_At := 0;
            Status := Machine.UART.Framing_Error;
         else
            Data := Frame (In_Data (In_First));
            In_First := In_First + 1;
         end if;
      end Get_Frame;
   end Line;

   package Port is new Machine.UART.Generic_Port
     (Line.Frame, Line.Is_Tx_Ready, Line.Put_Frame, Line.Is_Rx_Ready,
      Line.Get_Frame);
   package Server is new AVR_ISP.STK500 (Chip, Port, Clock);

   subtype Bytes is Byte_Array;
   EOP     : constant Byte := 16#20#;
   Good    : constant Bytes := (16#14#, 16#10#);
   Failed  : constant Bytes := (16#14#, 16#11#);
   No_Sync : constant Bytes := (1 => 16#15#);
   Enter   : constant Bytes := (16#50#, EOP);
   Erase   : constant Bytes := (16#52#, EOP);

   function Image (Data : Bytes) return String is
      Hex    : constant String := "0123456789ABCDEF";
      Result : String (1 .. 3 * Natural'Min (Data'Length, 24));
   begin
      for K in 1 .. Result'Length / 3 loop
         Result (3 * K - 2 .. 3 * K) :=
           (' ', Hex (Natural (Data (Data'First + K - 1) / 16) + 1),
            Hex (Natural (Data (Data'First + K - 1) mod 16) + 1));
      end loop;
      return Result;
   end Image;

   --  Everything that is there, as one burst
   function Talk (Data : Bytes; Error_At : Natural := 0) return Bytes is
   begin
      Line.To_Programmer (Data);
      Line.Break_At (Error_At);
      while Line.Is_Rx_Ready loop
         Server.Serve (10);
      end loop;
      return Line.Answer;
   end Talk;

   procedure Say (Name : String; Data, Want : Bytes; Also : Boolean := True;
                  Error_At : Natural := 0)
   is
      Got : constant Bytes := Talk (Data, Error_At);
   begin
      Check ("STK500: " & Name,
             Got = Want and then Also and then Mock.Offences = 0,
             Image (Got) & ", want" & Image (Want)
             & ", offences" & Mock.Offences'Image);
   end Say;

   function Load (Address : Natural) return Bytes is
     (16#55#, Byte (Address mod 256), Byte (Address / 256), EOP);
   function Prog (Kind : Character; Data : Bytes) return Bytes is
     ((16#64#, Byte (Data'Length / 256), Byte (Data'Length mod 256),
       Character'Pos (Kind)) & Data & EOP);
   function Read (Kind : Character; Length : Natural) return Bytes is
     (16#74#, Byte (Length / 256), Byte (Length mod 256),
      Character'Pos (Kind), EOP);
   function Universal (A, B, C, D : Byte) return Bytes is
     (16#56#, A, B, C, D, EOP);
   function Reason (Want : Outcome) return Bytes is
     (16#14#, Outcome'Pos (Want), 16#10#);
   Ask_Reason : constant Bytes := (16#41#, 16#A1#, EOP);

   procedure Check_Protocol is
      Zeros : constant Bytes (1 .. 256) := (others => 0);
   begin
      Chip.Close;
      Mock.Insert;
      Say ("sync", (16#30#, EOP), Good);
      Say ("sign on", (16#31#, EOP),
           (16#14#, 16#41#, 16#56#, 16#52#, 16#20#, 16#53#, 16#54#, 16#4B#,
            16#10#));
      Say ("version", (16#41#, 16#81#, EOP), (16#14#, 1, 16#10#));
      Say ("firmware mark", (16#41#, 16#A0#, EOP), (16#14#, 16#37#, 16#10#));
      Say ("unknown parameter", (16#41#, 16#99#, EOP),
           (16#14#, 16#99#, 16#11#));
      Say ("device parameters",
           (1 => 16#42#) & Zeros (1 .. 20) & EOP
           & (16#45#, 5, 1, 2, 3, 4, EOP), Good & Good);
      Say ("reading outside programming mode", (16#75#, EOP),
           (16#14#, 0, 0, 0, 16#11#));
      Say ("its reason", Ask_Reason, Reason (Not_Open));
      Say ("erasing outside programming mode", Erase, Failed,
           Mock.Erasures = 0);

      Say ("enter", Enter, Good, True);
      Check ("STK500: lines taken", not Mock.Are_Lines_Free);
      Say ("signature", (16#75#, EOP),
           (16#14#, 16#1E#, 16#95#, 16#0F#, 16#10#));
      Say ("clock", (16#41#, 16#A2#, EOP), (16#14#, 5, 16#10#));
      Say ("UNIVERSAL reads the high fuse", Universal (16#58#, 8, 0, 0),
           (16#14#, 16#D9#, 16#10#));
      Say ("UNIVERSAL writes no lock bits", Universal (16#AC#, 16#E0#, 0, 0),
           (16#14#, 0, 16#11#));
      Say ("its reason", Ask_Reason, Reason (Refused));
      Say ("UNIVERSAL does not erase", Universal (16#AC#, 16#80#, 0, 0),
           (16#14#, 0, 16#11#), Mock.Erasures = 0);
      declare
         Accepted : Natural := 0;
      begin
         for A in Byte loop
            for B in Byte loop
               declare
                  Got : constant Bytes := Talk (Universal (A, B, 0, 0));
               begin
                  if Got'Length /= 3 or else Got (Got'First) /= 16#14# then
                     Accepted := Natural'First;
                     exit;
                  elsif Got (Got'Last) = 16#10# then
                     Accepted := Accepted + 1;
                  end if;
               end;
            end loop;
         end loop;
         Check ("STK500: every UNIVERSAL AA BB 00 00",
                Accepted = 2 * 64 + 4 + 1 + 6 and then Mock.Offences = 0
                and then Mock.Erasures = 0 and then Mock.Page_Writes = 0,
                Accepted'Image);
      end;
      Say ("fuses, lock bits, single bytes",
           (16#62#, 0, 0, EOP) & (16#63#, 0, EOP) & (16#65#, 0, 0, 0, EOP)
           & (16#60#, 0, 0, EOP) & (16#61#, 0, EOP) & (16#40#, 1, 1, EOP),
           Failed & Failed & Failed & Failed & Failed & Failed,
           Mock.Page_Writes = 0);

      Say ("read flash", Load (64) & Read ('F', 4),
           Good & (16#14#, Mock.Flash (128), Mock.Flash (129),
                   Mock.Flash (130), Mock.Flash (131), 16#10#));
      Say ("read EEPROM", Load (1020) & Read ('E', 4),
           Good & (16#14#, Mock.EEPROM (1020), Mock.EEPROM (1021),
                   Mock.EEPROM (1022), Mock.EEPROM (1023), 16#10#));
      Say ("read past the end",
           Load (16#3FFF#) & Read ('F', 3) & Load (1021) & Read ('E', 4)
           & Load (16#4000#) & Read ('F', 2) & Read ('X', 1),
           Good & (16#14#, 0, 0, 0, 16#11#)
           & Good & (16#14#, 0, 0, 0, 0, 16#11#)
           & Good & (16#14#, 0, 0, 16#11#) & (16#14#, 0, 16#11#));
      Say ("read nothing, or too much", Read ('F', 0) & Read ('F', 257),
           Failed & Failed);

      Say ("no page before an erase", Load (0) & Prog ('F', Evil),
           Good & Failed, Mock.Page_Writes = 0);
      Say ("its reason", Ask_Reason, Reason (Not_Erased));
      Say ("erase", Erase, Good);
      Check ("STK500: erased", Mock.Erasures = 1);
      Say ("pages", Load (64) & Prog ('F', Evil) & Load (0)
           & Prog ('F', Evil), Good & Good & Good & Good);
      Check ("STK500: written", Holds (1, Evil) and then Holds (0, Evil)
             and then Mock.Page_Writes = 2);
      Say ("not aligned", Load (129) & Prog ('F', Evil), Good & Failed);
      Say ("behind the flash", Load (16#4000#) & Prog ('F', Evil),
           Good & Failed);
      Say ("half a page", Load (128) & Prog ('F', Evil (1 .. 64)),
           Good & Failed);
      Say ("two pages", Prog ('F', Zeros), Failed);
      Say ("no EEPROM", Prog ('E', Evil), Failed);
      Check ("STK500: nothing of this written", Mock.Page_Writes = 2);
      Say ("leave", (16#51#, EOP), Good);
      Check ("STK500: lines free", Mock.Are_Lines_Free);

      Mock.Insert ((Is_There => False, others => <>));
      Say ("nobody there", Enter, (16#14#, 16#13#));
      Say ("its reason", Ask_Reason, Reason (No_Target));
      Check ("STK500: lines free again", Mock.Are_Lines_Free);
   end Check_Protocol;

   procedure Check_Line_Faults is
      Before : Mock.Ticks;
   begin
      Chip.Close;
      Mock.Insert;
      Say ("garbage", (1, 2, 3, 16#FF#, 0, 16#30#), No_Sync);
      Say ("sync after it", (16#30#, EOP), Good);
      Say ("wrong end mark", (16#30#, 16#30#, EOP), No_Sync);
      Say ("cut off", Prog ('F', Evil) (1 .. 100), No_Sync);
      Say ("page of impossible length", (16#64#, 2, 0, 16#46#, 1, 2),
           No_Sync);
      Say ("damaged byte", Enter & Erase, No_Sync, Error_At => 1);
      --  The next byte must not take its place: here it would fit.
      Say ("damaged address", Load (16#2000#), No_Sync, Error_At => 2);
      Say ("damaged end mark", Erase, No_Sync, Mock.Erasures = 0, 2);
      Say ("sync at last", (16#30#, EOP), Good);

      Line.Is_Blocked := True;
      Say ("a port that takes nothing", (16#30#, EOP), (1 .. 0 => 0));
      Line.Is_Blocked := False;

      Say ("enter", Enter, Good);
      Before := Mock.Now;
      while Mock.Now - Before < 4_900_000 loop
         Server.Serve (100);
      end loop;
      Check ("STK500: still there after 4.9 s", not Mock.Are_Lines_Free);
      while Mock.Now - Before < 5_200_000 loop
         Server.Serve (100);
      end loop;
      Check ("STK500: lines free after 5 s", Mock.Are_Lines_Free);
      Say ("and the session is over", Erase, Failed, Mock.Erasures = 0);

      Say ("enter", Enter, Good);
      Before := Mock.Now;
      while Mock.Now - Before < 5_500_000 loop
         declare
            Ignored : constant Bytes := Talk ((1 => 16#FF#));
            pragma Unreferenced (Ignored);
         begin
            null;
         end;
      end loop;
      Check ("STK500: garbage does not keep a session",
             Mock.Are_Lines_Free);
   end Check_Line_Faults;

   --  Random commands, whole and broken, within one session.
   procedure Check_Noise is
      type Word is mod 2**32;
      State : Word := 16#1234_5678#;

      function Random (Below : Positive) return Natural is
      begin
         State := State xor (State * 2**13);
         State := State xor (State / 2**17);
         State := State xor (State * 2**5);
         return Natural (State mod Word (Below));
      end Random;

      Numbers : constant Bytes :=
        (16#30#, 16#41#, 16#50#, 16#51#, 16#52#, 16#55#, 16#56#, 16#60#,
         16#62#, 16#63#, 16#64#, 16#65#, 16#74#, 16#75#);
      Answers : Natural := 0;
   begin
      Chip.Close;
      Mock.Insert;
      for Round in 1 .. 20_000 loop
         declare
            Length : constant Positive := 1 + Random (12);
            Data   : Bytes (1 .. Length);
         begin
            for B of Data loop
               B := Byte (Random (256));
            end loop;
            Data (1) := Numbers (1 + Random (Numbers'Length));
            if Random (4) > 0 then
               Data (Length) := EOP;
            end if;
            if Data (1) = 16#56# and then Random (2) = 0 and then Length > 1
            then
               Data (2) := 16#AC#;
            end if;
            Answers := Answers + Talk (Data)'Length;
         end;
         exit when Mock.Offences /= 0;
      end loop;
      Check ("STK500: 20000 random commands",
             Mock.Offences = 0 and then Answers > 20_000
             and then Mock.Erasures > 0,
             "offences" & Mock.Offences'Image & ", erased"
             & Mock.Erasures'Image & ", answers" & Answers'Image);
   end Check_Noise;

   procedure Run (All_Ok : out Boolean) is
   begin
      Passed := True;
      Check_Opening;
      Check_Reading;
      Check_Writing;
      Check_Disturbances;
      Check_Parse;
      Check_Protocol;
      Check_Line_Faults;
      Check_Noise;
      Chip.Close;
      All_Ok := Passed;
   end Run;
end Avr_Isp_Checks;
