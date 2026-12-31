--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with Ada.Text_IO; use Ada.Text_IO;
with Interfaces;
with Machine; use Machine;
with Machine.Blocking.Bitbang_SPI;
with Machine.Blocking.Generic_SPI_Master, Machine.Blocking.Generic_Delays;
with Machine.GPIO.Generic_Digital_Out, Machine.GPIO.Generic_Digital_In;
with Machine.SPI.Generic_Chip_Select;
with CC2500, FrSky.Receiver, FrSky.Generic_Protocol;
with FrSky.D8.Protocol, FrSky.Auto.Protocol;
with Mock_D8_Link;
with Pulse_Train;
with Vital_Signs;

package body Rx_Checks
  with SPARK_Mode => Off     --  prints; the receiver is proved in spike 5's Rx_Board
is
   package Link renames Mock_D8_Link;
   use type Link.Microseconds;
   use type FrSky.Transmitter_Id, FrSky.RSSI_dBm, FrSky.Family;

   package Bus is new Machine.Blocking.Generic_SPI_Master (Link.Exchange);
   package CS_Pin is new Machine.GPIO.Generic_Digital_Out (Link.Set_CS);
   package CS is new Machine.SPI.Generic_Chip_Select
     (CS_Pin, Machine.SPI.Active_Low);
   package Wait is new Machine.Blocking.Generic_Delays
     (Link.Delay_Us, Link.Delay_Ms);
   package Radio is new CC2500 (Bus, CS, Wait);
   package GDO0 is new Machine.GPIO.Generic_Digital_In (Link.GDO0);
   use type Radio.Device_Status;

   Ok_So_Far : Boolean := True;

   procedure Check (Name : String; Ok : Boolean; Got : String := "") is
   begin
      Put_Line ((if Ok then "PASS  " else "FAIL  ") & "Receiver: " & Name
                & (if Got = "" then "" else ": got" & Got));
      Ok_So_Far := Ok_So_Far and Ok;
   end Check;

   --  With each protocol of the firmware that a D8 transmitter can bind.
   generic
      Name : String;
      with package Protocol is new FrSky.Generic_Protocol (<>);
   procedure Check_Radio_Link;

   procedure Check_Radio_Link is
      package Receiver is new FrSky.Receiver
        (Protocol, Radio, GDO0, Link.Ticks, 1_000, Link.Now);
      use type Receiver.Event;

      procedure Check (What : String; Ok : Boolean; Got : String := "") is
      begin
         Rx_Checks.Check (Name & ": " & What, Ok, Got);
      end Check;

      type Tally is array (Receiver.Event) of Natural;

      --  Poll until Stop_At happens or the time is up; count the events.
      procedure Run_For (Ms : Link.Microseconds; Count : out Tally;
                         Stop_At : Receiver.Event := Receiver.None)
      is
         Deadline : constant Link.Microseconds := Link.Time + Ms * 1_000;
         What     : Receiver.Event;
      begin
         Count := (others => 0);
         while Link.Time < Deadline loop
            Receiver.Poll (What);
            Count (What) := Count (What) + 1;
            exit when What /= Receiver.None and then What = Stop_At;
         end loop;
      end Run_For;

      Count  : Tally;
      B      : Protocol.Full_Binding;
      Start  : Link.Microseconds;
      Before : Natural;
      Reply  : Byte_Array (1 .. 18);
      Moved  : constant Link.Widths :=
        (1_500, 3_000, 2_250, 1_650, 1_200, 3_300, 2_249, 2_047);
   begin
      Link.Power_Up (Part_Number => 0);
      Receiver.Start_Binding;
      Run_For (10, Count, Receiver.Radio_Fault);
      Check ("another chip is refused",
             Count (Receiver.Radio_Fault) = 1
             and then Receiver.Radio_Status = Radio.Not_Found);

      --  Binding. The transmitter is heard at offsets 20 .. 60 only.
      Link.Power_Up;
      Link.Set_Id (16#D7#, 16#2D#);
      Link.Set_Audible_Offsets (20, 60);
      Receiver.Start_Binding;
      --  Not so long that the transmitter starts in the middle of a search for
      --  D8's offsets: the first one found is then only a part of the range,
      --  and the middle of that part up to 16 steps off.
      Run_For (8_300, Count);
      Check ("nobody binding: keeps trying",
             Count (Receiver.Bound) = 0
             and then Count (Receiver.Radio_Fault) = 0);
      Link.Transmit (Link.Binding);
      Run_For (10_000, Count, Receiver.Bound);
      B := Receiver.Current_Binding;
      Check ("binds", Count (Receiver.Bound) = 1);
      Check ("knows that it is D8", Receiver.Speaks = FrSky.Family_D8);
      Check ("learns the transmitter's id", B.Common.Id = (16#D7#, 16#2D#));
      Check ("learns the hop table",
             (for all I in B.Common.Hops'Range =>
                Byte (B.Common.Hops (I)) = Link.Hop (Natural (I))));
      Check ("finds the middle of the audible offsets (40)",
             Integer (B.Common.Offset) in 37 .. 43, B.Common.Offset'Image);

      --  Normal operation.
      Link.Set_Widths (Moved);
      Link.Transmit (Link.Sending);
      Receiver.Start (B);
      Check ("before the first packet: failsafe, for a serial output",
             Receiver.Current_Reception.In_Failsafe
             and then Receiver.Current_Reception.Frame_Lost);
      Run_For (2_000, Count, Receiver.New_Channels);
      Check ("finds the transmitter within 2 s", Receiver.Is_Locked);
      Check ("decodes all channels",
             (for all C in FrSky.Channel =>
                Natural (Receiver.Current_Channels (C))
                = Moved (Integer (C))));
      Check ("reports the signal strength (-88 dBm)",
             Receiver.RSSI = -88, Receiver.RSSI'Image);

      Before := Link.Sent - Link.Delivered;
      Run_For (5_000, Count);
      Check ("5 s: every packet arrives",
             Link.Sent - Link.Delivered = Before
             and then Count (Receiver.New_Channels) in 415 .. 418,
             Count (Receiver.New_Channels)'Image);
      Check ("5 s: telemetry in every fourth slot, all heard",
             Link.Replies_Missed = 0 and then Link.Replies_Heard in 138 .. 140,
             Link.Replies_Heard'Image & " heard,"
             & Link.Replies_Missed'Image & " missed");
      Reply := Link.Last_Reply;
      Check ("telemetry: length, id, signal strength, echo",
             Reply (1) = 17 and then Reply (2) = 16#D7#
             and then Reply (3) = 16#2D#
             and then Reply (6) = 44
             and then Reply (8) in Link.Last_Echo - 1 .. Link.Last_Echo);
      Check ("every hop used its own calibration",
             Link.Uncalibrated_Hops = 0, Link.Uncalibrated_Hops'Image);

      Check ("a serial output gets eight channels, good ones",
             not Receiver.Current_Reception.Sixteen
             and then not Receiver.Current_Reception.Frame_Lost
             and then not Receiver.Current_Reception.In_Failsafe);

      --  Interference.
      Link.Lose (60);
      Run_For (720, Count);
      Check ("60 lost packets: no signal loss reported",
             Count (Receiver.Signal_Lost) = 0);
      Before := Link.Sent - Link.Delivered;
      Run_For (1_000, Count);
      Check ("... and still hopping in step afterwards",
             Link.Sent - Link.Delivered = Before
             and then Count (Receiver.New_Channels) in 82 .. 84,
             Count (Receiver.New_Channels)'Image);

      Link.Set_Widths ((3_301, others => 2_250));
      Run_For (100, Count);
      Check ("an impossible pulse width is not passed on",
             Count (Receiver.New_Channels) = 0
             and then Natural (Receiver.Current_Channels (1)) = Moved (1));
      Run_For (2_000, Count);
      Check ("... nor kept up for more than 1 s by such packets",
             Count (Receiver.Signal_Lost) = 1 and then Receiver.Is_Locked,
             Count (Receiver.Signal_Lost)'Image);
      Link.Set_Widths (Moved);
      Run_For (100, Count);
      Check ("... good ones count again at once",
             Count (Receiver.New_Channels) in 7 .. 9);

      --  Loss and return.
      Link.Transmit (Link.Off);
      Start := Link.Time;
      Run_For (3_000, Count, Receiver.Signal_Lost);
      Check ("transmitter off: reported after 1 s",
             Count (Receiver.Signal_Lost) = 1
             and then Link.Time - Start in 970_000 .. 1_010_000,
             Link.Microseconds'Image (Link.Time - Start));
      Run_For (3_000, Count);
      Check ("... once", Count (Receiver.Signal_Lost) = 0
             and then not Receiver.Is_Locked);
      Link.Set_Id (16#D7#, 16#2E#);
      Link.Transmit (Link.Sending);
      Run_For (3_000, Count);
      Check ("a foreign transmitter is ignored",
             Count (Receiver.New_Channels) = 0 and then Link.Delivered > 0);
      Link.Set_Id (16#D7#, 16#2D#);
      Link.Set_Widths (Moved);
      Link.Transmit (Link.Sending);
      Run_For (3_000, Count, Receiver.New_Channels);
      Check ("the own one is found again",
             Count (Receiver.New_Channels) = 1 and then Receiver.Is_Locked);

      Link.Power_Up;                           --  the chip alone
      Run_For (3_000, Count);
      Check ("the radio has lost its settings: reported as signal loss",
             Count (Receiver.Signal_Lost) = 1);
      Run_For (12_000, Count, Receiver.New_Channels);
      Check ("... and cured by setting it up again", Receiver.Is_Locked);
   end Check_Radio_Link;

   procedure Check_D8 is new Check_Radio_Link ("D8", FrSky.D8.Protocol);
   procedure Check_Auto is new Check_Radio_Link ("Auto", FrSky.Auto.Protocol);

   procedure Check_Bitbang is
      --  A device that shifts out Reply while it shifts Seen in, mode 0.
      Line, Clock : Machine.GPIO.Level := Machine.GPIO.Low;
      Reply : Interfaces.Unsigned_16 := 16#C35A#;
      Seen  : Interfaces.Unsigned_16 := 0;
      use Interfaces;
      use type Machine.GPIO.Level, Machine.SPI.Transaction_Status;

      procedure Set_SCK (To : Machine.GPIO.Level) is
      begin
         if To = Machine.GPIO.High and then Clock = Machine.GPIO.Low then
            Seen := Seen * 2 + (if Line = Machine.GPIO.High then 1 else 0);
         elsif To = Machine.GPIO.Low and then Clock = Machine.GPIO.High then
            Reply := Reply * 2;
         end if;
         Clock := To;
      end Set_SCK;
      procedure Set_MOSI (To : Machine.GPIO.Level) is
      begin
         Line := To;
      end Set_MOSI;
      function Get_MISO return Machine.GPIO.Level is
        (if Reply >= 16#8000# then Machine.GPIO.High else Machine.GPIO.Low);

      package SCK  is new Machine.GPIO.Generic_Digital_Out (Set_SCK);
      package MOSI is new Machine.GPIO.Generic_Digital_Out (Set_MOSI);
      package MISO is new Machine.GPIO.Generic_Digital_In (Get_MISO);
      package SPI  is new Machine.Blocking.Bitbang_SPI (SCK, MOSI, MISO);
      RX     : Byte_Array (1 .. 2);
      Status : Machine.SPI.Transaction_Status := Machine.SPI.Ok;
   begin
      SPI.Exchange ((16#1E#, 16#A7#), RX, 0, Status);
      Check ("software SPI: both directions",
             Status = Machine.SPI.Ok and then Seen = 16#1EA7#
             and then RX = (16#C3#, 16#5A#)
             and then Clock = Machine.GPIO.Low);
      SPI.Exchange ((1 => 0), RX, 0, Status);
      Check ("software SPI: unequal lengths are refused",
             Status = Machine.SPI.Other_Error);
   end Check_Bitbang;

   procedure Check_Pulses is
      type Channel is range 1 .. 3;
      type Tick is mod 2 ** 16;
      High   : array (Channel) of Boolean := (others => False);
      Length : array (Channel) of Tick := (others => 0);
      Total, W : Tick := 0;
      Shortest : Tick := Tick'Last;
      Overlap  : Boolean := False;

      procedure Drive (C : Channel; High : Boolean) is
      begin
         Check_Pulses.High (C) := High;
      end Drive;
      package Train is new Pulse_Train (Channel, Tick, 40_000, 4_400, Drive);

      procedure One_Frame (Steps : Positive) is
         On : Natural;
      begin
         Total := 0;
         Length := (others => 0);
         for S in 1 .. Steps loop
            Train.Step (W);
            Total := Total + W;
            On := 0;
            for C in Channel loop
               if High (C) then
                  Length (C) := Length (C) + W;
                  On := On + 1;
               end if;
            end loop;
            Overlap := Overlap or else On > 1;
         end loop;
      end One_Frame;
   begin
      One_Frame (1);
      Check ("pulses: none before the first Set",
             Total = 40_000 and then Length = (0, 0, 0));
      Train.Set ((3_000, 2_000, 4_400));
      One_Frame (4);
      Check ("pulses: one per channel, as long as asked, one after the other",
             Length = (3_000, 2_000, 4_400) and then not Overlap);
      Check ("pulses: the frame keeps its length", Total = 40_000);
      Train.Step (W);
      Train.Set ((1_000, 1_000, 1_000));
      Train.Set ((2_001, 2_002, 2_003));
      Train.Step (W);
      Check ("pulses: Set, even twice, does not touch the running frame",
             W = 2_000);
      Train.Step (W);
      Check ("... to its last pulse", W = 4_400);
      Train.Step (W);
      One_Frame (4);
      Check ("... and the last order is the next frame",
             Length = (2_001, 2_002, 2_003) and then Total = 40_000);
      Train.Step (W);                          --  the next frame has begun
      Train.Stop;
      Train.Step (W);
      Check ("pulses: Stop does not cut the running frame short", High (2));
      One_Frame (2);
      One_Frame (2);
      Check ("pulses: ... but is the last one",
             Length = (0, 0, 0) and then High = (False, False, False));

      --  A channel without a pulse must not become a wait of nothing: the
      --  timer would match only after a whole turn.
      Train.Set ((0, 2_000, 0));
      Total := 0;
      Length := (others => 0);
      for S in 1 .. 4 loop
         Train.Step (W);
         Shortest := Tick'Min (Shortest, W);
         Total := Total + W;
         for C in Channel loop
            Length (C) := Length (C) + (if High (C) then W else 0);
         end loop;
      end loop;
      Check ("pulses: none for a channel with the width 0, the others as ever",
             Length = (0, 2_000, 0) and then Total = 40_000);
      Check ("pulses: ... and Step is always given time", Shortest >= 100,
             Shortest'Image);
      Train.Set ((0, 0, 0));
      One_Frame (4);
      Check ("pulses: ... even for all channels",
             Length = (0, 0, 0) and then Total = 40_000);
   end Check_Pulses;

   procedure Check_Vital_Signs is
      Alive : Boolean;

      --  So many beats of the clock, 25 rounds of the main loop for each.
      function Served (Clock, Pulses : Natural; New_Values : Boolean := False)
        return Natural
      is
         N : Natural := 0;
      begin
         for Beat in 1 .. Natural'Max (Clock, Pulses) loop
            if Beat <= Clock then
               Vital_Signs.Clock_Beat;
            end if;
            if Beat <= Pulses then
               Vital_Signs.Pulse_Beat;
            end if;
            if New_Values then
               Vital_Signs.Values_Set;
            end if;
            for Round in 1 .. 25 loop
               Vital_Signs.Examine (Alive);
               N := N + Boolean'Pos (Alive);
            end loop;
         end loop;
         return N;
      end Served;

      N : Natural;
   begin
      N := Served (Clock => 0, Pulses => 100);
      Check ("alive: not without the clock's interrupt", N = 0, N'Image);
      N := Served (Clock => 100, Pulses => 0);
      Check ("alive: while binding, there are no pulses", N = 100, N'Image);
      Vital_Signs.Expect_Pulse_Beats;
      N := Served (Clock => 100, Pulses => 0);
      Check ("alive: in operation, not without the pulse interrupt", N = 0,
             N'Image);
      N := Served (Clock => 0, Pulses => 100);     --  one beat was left over
      Check ("alive: ... nor without the clock's", N = 1, N'Image);
      N := Served (Clock => 1_000, Pulses => 1_000);
      Check ("alive: no transmitter for a long time", N = 1_000, N'Image);
      N := Served (Clock => 1_000, Pulses => 1_000, New_Values => True);
      Check ("alive: new values again and again", N = 1_000, N'Image);
      N := Served (Clock => 1_000, Pulses => 1_000);
      Check ("alive: not while old values are being output",
             N < Vital_Signs.Oldest and then N * 328 > 10_000, N'Image);
      Vital_Signs.Values_May_Stay;
      N := Served (Clock => 1_000, Pulses => 1_000);
      Check ("alive: ... but when the failsafe has set in", N = 1_000, N'Image);
   end Check_Vital_Signs;

   procedure Run (All_Ok : out Boolean) is
   begin
      Check_D8;
      Check_Auto;
      Check_Bitbang;
      Check_Pulses;
      Check_Vital_Signs;
      All_Ok := Ok_So_Far;
   end Run;
end Rx_Checks;
