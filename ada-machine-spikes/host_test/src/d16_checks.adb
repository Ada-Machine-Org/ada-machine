--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with Ada.Text_IO; use Ada.Text_IO;
with Machine; use Machine;
with Machine.Blocking.Generic_SPI_Master, Machine.Blocking.Generic_Delays;
with Machine.GPIO.Generic_Digital_Out, Machine.GPIO.Generic_Digital_In;
with Machine.SPI.Generic_Chip_Select;
with CC2500, FrSky.Receiver, FrSky.Generic_Protocol;
with FrSky.D16.Protocol, FrSky.Auto.Protocol;
with Mock_D16_Link;

package body D16_Checks
  with SPARK_Mode => Off     --  prints; spike 5's Rx_Board proves the receiver
is
   package Link renames Mock_D16_Link;
   package D16  renames FrSky.D16;
   use type Link.Microseconds, Link.Variant;
   use type FrSky.Transmitter_Id, FrSky.RSSI_dBm;
   use type FrSky.Servo_Pulse, FrSky.Bank_Set, FrSky.Family;
   use type FrSky.Channels;
   use type D16.Details, D16.Checksum, FrSky.Displayed_RSSI;
   use type D16.Region, D16.Version;

   package Bus is new Machine.Blocking.Generic_SPI_Master (Link.Exchange);
   package CS_Pin is new Machine.GPIO.Generic_Digital_Out (Link.Set_CS);
   package CS is new Machine.SPI.Generic_Chip_Select
     (CS_Pin, Machine.SPI.Active_Low);
   package Wait is new Machine.Blocking.Generic_Delays
     (Link.Delay_Us, Link.Delay_Ms);
   package Radio is new CC2500 (Bus, CS, Wait);
   package GDO0 is new Machine.GPIO.Generic_Digital_In (Link.GDO0);

   Ok_So_Far : Boolean := True;

   procedure Check (Name : String; Ok : Boolean; Got : String := "") is
   begin
      Put_Line ((if Ok then "PASS  " else "FAIL  ") & "D16: " & Name
                & (if Got = "" then "" else ": got" & Got));
      Ok_So_Far := Ok_So_Far and Ok;
   end Check;

   --  ---- Packets ----

   procedure Check_Packets is
      --  A data packet as the DIY-Multiprotocol-TX-Module's source quotes
      --  it, captured from a transmitter (FCC, version 1).
      Captured : constant D16.Packet :=
        (16#1D#, 16#B3#, 16#FD#, 16#02#, 16#56#, 16#07#, 16#15#, 16#00#,
         16#00#, 16#00#, 16#04#, 16#40#, 16#00#, 16#04#, 16#40#, 16#00#,
         16#04#, 16#40#, 16#00#, 16#04#, 16#40#, 16#08#, 16#00#, 16#00#,
         16#00#, 16#00#, 16#00#, 16#00#, 16#96#, 16#12#, 16#E0#, 16#B0#,
         others => 0);
      --  Telemetry of FrSky's own receivers, as the Deviation project's
      --  source quotes it. All begin with 14, 16#20#, 16#E6#.
      type Reply is array (1 .. 12) of Byte;
      Replies : constant array (1 .. 6) of Reply :=
        ((16#02#, 16#BF#, 16#32#, 16#06#, 16#03#, 16#F1#, 16#D3#, 16#00#,
          16#00#, 16#00#, 16#8E#, 16#AD#),
         (16#02#, 16#CB#, 16#10#, 16#06#, 16#00#, 16#00#, 16#00#, 16#7E#,
          16#1A#, 16#10#, 16#6A#, 16#1A#),
         (16#02#, 16#2D#, 16#03#, 16#06#, 16#00#, 16#00#, 16#00#, 16#7E#,
          16#1A#, 16#10#, 16#B1#, 16#20#),
         (16#02#, 16#D7#, 16#32#, 16#06#, 16#00#, 16#00#, 16#00#, 16#7E#,
          16#1A#, 16#10#, 16#C6#, 16#72#),
         (16#02#, 16#2D#, 16#21#, 16#06#, 16#00#, 16#00#, 16#00#, 16#7E#,
          16#1A#, 16#10#, 16#91#, 16#BB#),
         (16#02#, 16#DA#, 16#10#, 16#06#, 16#00#, 16#00#, 16#00#, 16#7E#,
          16#1A#, 16#10#, 16#96#, 16#89#));
      Good  : Boolean := True;
      P     : D16.Packet := Captured;
      Empty : D16.Packet := Captured;
      L     : D16.Link;
      D     : D16.Details := (Number => 16#15#, others => <>);
      V     : FrSky.Channel_Banks :=
        (others => (others => FrSky.Servo_Pulse'First));
      Fresh : FrSky.Bank_Set;
      R     : D16.Telemetry_Frame;
      Last  : D16.Frame_Index;
      Read  : D16.Details;
      Valid : Boolean;

      function Answer (To : Byte) return Byte is
        (D16.To_Byte (D16.Answer (D16.To_Sequence (To))));
   begin
      Check ("a captured packet is intact", D16.Is_Intact (P, D));
      for I in 4 .. 30 loop
         P (I) := P (I) xor 16#40#;
         Good := Good and then not D16.Is_Intact (P, D);
         P (I) := Captured (I);
      end loop;
      Check ("... but not with a wrong bit, wherever", Good);
      P (1) := 30;
      Check ("... nor with an unknown length", not D16.Is_Intact (P, D));
      D16.Follow (Captured, D, L);
      Check ("... it hops by 29", D16.Step (L)'Image = " 29",
             D16.Step (L)'Image);
      Check ("... it is for receiver number 21 only",
             D16.Is_Own (Captured, (16#B3#, 16#FD#), D)
             and then not D16.Is_Own (Captured, (16#B3#, 16#FD#),
                                      (Number => 16#14#, others => <>))
             and then not D16.Is_Own (Captured, (16#B3#, 16#FC#), D));
      D16.Take_Channels (Captured, D, V, Fresh);
      Check ("... all sticks are in the middle, 1500 us",
             Fresh = (True, False)
             and then (for all C of V (FrSky.Lower) => C = 2_250));

      --  Places 1 to 8: lower 1, upper 1, lower 0, upper 0, the others lower
      --  and in the middle.
      Empty (10 .. 15) := (16#01#, 16#10#, 16#80#, 16#00#, 16#00#, 16#80#);
      D16.Take_Channels (Empty, D, V, Fresh);
      Check ("the lowest value is a pulse, 0 is none, in either bank",
             Fresh = (True, True)
             and then V (FrSky.Lower) (1) = 1_227
             and then V (FrSky.Upper) (2) = 1_227
             and then V (FrSky.Lower) (2) = 2_250
             and then V (FrSky.Lower) (3) = FrSky.No_Value
             and then V (FrSky.Upper) (4) = FrSky.No_Value
             and then V (FrSky.Lower) (4) = 2_250);
      for Pair in 0 .. 3 loop
         Empty (10 + 3 * Pair .. 12 + 3 * Pair) := (16#00#, 16#08#, 16#80#);
      end loop;
      D16.Take_Channels (Empty, D, V, Fresh);
      Check ("... and a packet of nothing but 0 brings no values",
             Fresh = (False, False)
             and then V (FrSky.Upper) = FrSky.No_Channels
             and then V (FrSky.Lower) (8) = 2_250);

      Good := True;
      for R of Replies loop
         declare
            B : Byte_Array (1 .. 10);
         begin
            for I in B'Range loop
               B (I) := R (I);
            end loop;
            Good := Good and then D16.Checksum_Of (B) =
              D16.Checksum (R (11)) * 256 + D16.Checksum (R (12));
         end;
      end loop;
      Check ("the checksum of six captured telemetry frames", Good);

      --  Pairs of a transmitter's and a receiver's sequence byte.
      Check ("sequence bytes: answers",
             Answer (16#08#) = 16#88# and then Answer (16#80#) = 16#10#
             and then Answer (16#10#) = 16#11#
             and then Answer (16#21#) = 16#22#
             and then Answer (16#32#) = 16#33#
             and then Answer (16#03#) = 16#00#);
      D16.Make_Reply ((16#20#, 16#E6#), L, -88, 50, 0, R, Last);
      Check ("telemetry: signal strength, 44 for -88 dBm",
             R (1 .. 7) = (14, 16#20#, 16#E6#, 2, 16#80# + 44, 16#88#, 0),
             R (5)'Image);
      D16.Make_Reply ((16#20#, 16#E6#), L, -88, 50, 0, R, Last);
      Check ("telemetry: ... and voltage in turn", R (5) = 50, R (5)'Image);
      Check ("telemetry: the signal strength stays in range",
             FrSky.To_Display (FrSky.RSSI_dBm'First) = 1
             and then FrSky.To_Display (FrSky.RSSI_dBm'Last) = 127);

      Good := True;
      for Region in D16.Region loop
         for Version in D16.Version loop
            for Bank in FrSky.Bank loop
               for Tele in Boolean loop
                  for N in D16.Receiver_Number loop
                     D := (Region, Version, N, Bank, Tele);
                     D16.To_Details
                       (FrSky.Family_D16, D16.To_Image (D), Read, Valid);
                     Good := Good and then Valid and then Read = D;
                  end loop;
               end loop;
            end loop;
         end loop;
      end loop;
      Check ("the details survive being stored", Good);
      --  Region 1, version 2, bank 4, telemetry 8: what receivers have
      --  stored since the first D16 firmware.
      Check ("... as the bytes they have always been",
             D16.To_Image ((D16.LBT, D16.V1, 7, FrSky.Lower, True)) = (8, 7)
             and then D16.To_Image ((D16.FCC, D16.V1, 7, FrSky.Lower, False))
                      = (1, 7)
             and then D16.To_Image ((D16.LBT, D16.V2, 7, FrSky.Lower, False))
                      = (2, 7)
             and then D16.To_Image ((D16.LBT, D16.V1, 7, FrSky.Upper, False))
                      = (4, 7));
      Good := True;
      for B in Byte range 16 .. 255 loop
         D16.To_Details (FrSky.Family_D16, (B, 7), Read, Valid);
         Good := Good and then not Valid;
      end loop;
      Check ("... and other bytes are not taken for a binding", Good);
   end Check_Packets;

   procedure Check_Hops is
      type Table is array (0 .. 46) of Natural;
      --  Computed outside Ada from the published rule.
      LBT_1C0E : constant Table :=
        (2, 37, 72, 107, 142, 177, 212, 12, 47, 82, 117, 152, 187, 222, 22,
         57, 92, 127, 162, 197, 232, 32, 67, 102, 137, 172, 207, 7, 42, 77,
         112, 147, 182, 220, 17, 52, 89, 122, 157, 192, 227, 27, 62, 97, 132,
         167, 202);
      FCC_1C0E : constant Table :=
        (2, 37, 72, 107, 142, 179, 212, 12, 49, 82, 117, 152, 187, 222, 22,
         57, 92, 127, 162, 197, 232, 32, 67, 102, 137, 172, 207, 7, 42, 77,
         112, 147, 182, 217, 17, 52, 87, 122, 157, 192, 227, 27, 62, 97, 132,
         167, 202);
      LBT_2DD7 : constant Table :=
        (2, 30, 60, 90, 120, 150, 180, 210, 5, 35, 65, 95, 125, 155, 185,
         215, 10, 40, 70, 100, 132, 160, 190, 220, 15, 45, 75, 105, 135, 165,
         195, 225, 20, 50, 80, 110, 140, 170, 200, 230, 25, 55, 85, 115, 145,
         175, 205);
      function Same (T : FrSky.Hop_Table; Want : Table) return Boolean is
        (for all H in FrSky.Hop_Index =>
           Natural (T (H)) = Want (Natural (H)));

      procedure Compare (V : Link.Variant; R : D16.Region) is
         Good : Boolean := True;
         T    : FrSky.Hop_Table;
      begin
         Link.Set_Variant (V);
         for A in Byte loop
            for B in Byte loop
               Link.Set_Id (A, B);
               T := D16.Hops_Of ((FrSky.Address (A), FrSky.Address (B)), R);
               Good := Good
                 and then (for all H in T'Range =>
                             Byte (T (H)) = Link.Hop (Natural (H)));
            end loop;
         end loop;
         Check (V'Image & ": the hop tables of all identities, computed twice",
                Good);
      end Compare;
   begin
      Check ("version 2's hop tables: three known ones",
             Same (D16.Hops_Of ((16#0E#, 16#1C#), D16.LBT), LBT_1C0E)
             and then Same (D16.Hops_Of ((16#0E#, 16#1C#), D16.FCC), FCC_1C0E)
             and then Same (D16.Hops_Of ((16#D7#, 16#2D#), D16.LBT),
                            LBT_2DD7));
      Compare (Link.LBT_2, D16.LBT);
      Compare (Link.FCC_2, D16.FCC);
   end Check_Hops;

   --  ---- On air ----

   --  With each protocol of the firmware that a D16 transmitter can bind.
   generic
      With_Protocol : String;
      with package Protocol is new FrSky.Generic_Protocol (<>);
      with function As_D16 (D : Protocol.Details) return D16.Details;
   procedure Check_Radio_Link;

   procedure Check_Radio_Link is
      package Receiver is new FrSky.Receiver
        (Protocol, Radio, GDO0, Link.Ticks, 1_000, Link.Now);
      use type Receiver.Event;

      type Tally is array (Receiver.Event) of Natural;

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

      procedure Pass (Ms : Link.Microseconds) is
         Unused : Tally;
      begin
         Run_For (Ms, Unused);
      end Pass;

      --  1024 raw is 1500 us, 2250 in the receiver's unit.
      function Shown (Raw : Natural) return Natural is (Raw + 1_226);

      Moved : constant Link.Values :=
        (1_024, 1, 2_046, 2, 512, 1_536, 1_023, 1_807,
         100, 200, 300, 400, 500, 600, 700, 800);
      Other : constant Link.Values :=
        (11, 22, 33, 44, 55, 66, 77, 88,
         900, 1_000, 1_100, 1_200, 1_300, 1_400, 1_500, 1_600);

      function Shows (First : Natural) return Boolean is
        (for all C in FrSky.Channel =>
           Natural (Receiver.Current_Channels (C))
           = Shown (Moved (First + Integer (C))));

      procedure Bind_To (V : Link.Variant; Number : Byte;
                         Telemetry_Off, Upper : Boolean; Bound : out Boolean)
      is
         Count : Tally;
      begin
         Link.Set_Variant (V);
         Link.Power_Up;
         Link.Set_Id (16#D7#, 16#2D#);
         Link.Set_Audible_Offsets (-30, 10);
         Link.Set_Receiver_Number (Number);
         Link.Set_Bind_Flags (Telemetry_Off, Upper);
         Link.Transmit (Link.Binding);
         Receiver.Start_Binding;
         Run_For (12_000, Count, Receiver.Bound);
         Bound := Count (Receiver.Bound) = 1;
      end Bind_To;

      procedure Check_Variant (V : Link.Variant) is
         Name   : constant String := V'Image & ": ";
         Count  : Tally;
         Bound  : Boolean;
         B      : Protocol.Full_Binding;
         Before : Natural;
         Start  : Link.Microseconds;

         procedure Check (What : String; Ok : Boolean; Got : String := "") is
         begin
            D16_Checks.Check (With_Protocol & Name & What, Ok, Got);
         end Check;

         --  Each channel of a bank is as it was sent, those not mentioned
         --  have no value.
         function Has (B : FrSky.Bank; V : Link.Values; Count : Natural)
           return Boolean is
           (for all C in FrSky.Channel =>
              Natural (Receiver.Current_Reception.Values (B) (C))
                = (if Integer (C) > Count then 0
                   else Shown (V (Integer (C)
                                  + (if B in FrSky.Upper then 8 else 0)))));

         --  A transmitter that behaves like an X-Lite; bound for channels 1
         --  to 8.
         procedure Check_By_Place is
            Right : Boolean := True;
            What  : Receiver.Event;
            First : Natural := 0;              --  values in the first packet
         begin
            Link.Set_Scheme (Link.By_Place);
            Link.Set_Sixteen (False);
            Run_For (1_100, Count);
            Run_For (3_000, Count);
            Check ("by place, 8 channels: no more are heard",
                   not Receiver.Hears_Sixteen and then Shows (0)
                   and then Has (FrSky.Upper, Moved, 0)
                   and then Count (Receiver.Signal_Lost) = 0);

            --  Just switched on: what has not come yet has no value.
            Receiver.Start (Receiver.Current_Binding);
            Start := Link.Time;
            while Link.Time - Start < 3_000_000 loop
               Receiver.Poll (What);
               if Receiver."=" (What, Receiver.New_Channels) then
                  if First = 0 then
                     for V of Receiver.Current_Channels loop
                        First := First
                          + Boolean'Pos (FrSky."/=" (V, FrSky.No_Value));
                     end loop;
                  end if;
                  for C in FrSky.Channel loop
                     Right := Right
                       and then Natural (Receiver.Current_Channels (C))
                         in 0 | Shown (Moved (Integer (C)));
                  end loop;
               end if;
            end loop;
            Check ("... after a start, no channel has a value it was not sent",
                   Right and then First in 1 .. 7 and then Shows (0),
                   First'Image & " values in the first packet");

            Link.Set_Sixteen (True);
            Pass (50);
            Check ("... 16 now: noticed at once, all there",
                   Receiver.Hears_Sixteen and then Shows (0)
                   and then Has (FrSky.Upper, Moved, 8));
            --  A stick that moves for longer than the hold time leaves no
            --  room for the upper channel in its place.
            Link.Move_Stick (2, True);
            Run_For (3_000, Count);
            Check ("... a moving stick: the upper value it displaces stays",
                   Receiver.Hears_Sixteen
                   and then Has (FrSky.Upper, Moved, 8)
                   and then Count (Receiver.Signal_Lost) = 0);
            Link.Move_Stick (2, False);
            Link.Set_Values (Moved);
            Pass (50);

            Link.Set_Upper (4);
            Pass (50);
            Check ("... 12: the last four are gone, and only they",
                   Receiver.Hears_Sixteen and then Shows (0)
                   and then Has (FrSky.Upper, Moved, 4));
            Link.Set_Sixteen (False);
            Run_For (1_100, Count);
            Check ("... 8 again: noticed after 1 s, no gap in 1 to 8",
                   not Receiver.Hears_Sixteen and then Shows (0)
                   and then Has (FrSky.Upper, Moved, 0)
                   and then Count (Receiver.Signal_Lost) = 0);
            Link.Set_Sixteen (True);
            Link.Set_Scheme (Link.By_Packet);
            Pass (100);
         end Check_By_Place;

         --  The same; bound for channels 9 to 16.
         procedure Check_Upper_By_Place is
         begin
            Link.Set_Scheme (Link.By_Place);
            Pass (100);
            Check ("by place, for channels 9 to 16: all there", Shows (8));
            Link.Set_Sixteen (False);
            Start := Link.Time;
            Run_For (3_000, Count, Receiver.Signal_Lost);
            Check ("... the transmitter now has 8: signal loss after 1 s",
                   Count (Receiver.Signal_Lost) = 1
                   and then Count (Receiver.New_Channels) <= 1
                   and then Link.Time - Start in 970_000 .. 1_020_000,
                   Link.Microseconds'Image (Link.Time - Start));
            Run_For (2_000, Count);
            Check ("... and never a value",
                   Count (Receiver.New_Channels) = 0
                   and then Has (FrSky.Upper, Moved, 0)
                   and then Receiver.Is_Locked);
            Link.Set_Scheme (Link.By_Packet);
            Link.Set_Sixteen (True);
            Pass (100);
         end Check_Upper_By_Place;
      begin
         Link.Transmit (Link.Off);
         Link.Set_Sixteen (False);
         Link.Set_Flag (0);
         Link.Set_Values (Moved);
         Bind_To (V, 5, Telemetry_Off => False, Upper => False, Bound => Bound);
         B := Receiver.Current_Binding;
         Check ("binds", Bound);
         Check ("knows that it is D16", Receiver.Speaks = FrSky.Family_D16);
         Check ("learns who, where and what",
                B.Common.Id = (16#D7#, 16#2D#)
                and then (for all I in B.Common.Hops'Range =>
                            Byte (B.Common.Hops (I)) = Link.Hop (Natural (I)))
                and then As_D16 (B.Details) =
                  (Made_For  => (if V in Link.LBT_1 | Link.LBT_2 then D16.LBT
                                 else D16.FCC),
                   Speaks    => (if V in Link.LBT_1 | Link.FCC_1 then D16.V1
                                 else D16.V2),
                   Number    => 5, Outputs => FrSky.Lower, Telemetry => True));
         Check ("finds the middle of the audible offsets (-10)",
                Integer (B.Common.Offset) in -13 .. -7, B.Common.Offset'Image);

         Link.Transmit (Link.Sending);
         Receiver.Start (B);
         Run_For (3_000, Count, Receiver.New_Channels);
         Check ("finds the transmitter within 3 s", Receiver.Is_Locked);
         Check ("decodes all channels", Shows (0));
         Check ("8 channels: a serial output is told so",
                not Receiver.Hears_Sixteen
                and then not Receiver.Current_Reception.In_Failsafe
                and then not Receiver.Current_Reception.Frame_Lost);
         Check ("signal strength (-88 dBm)",
                Receiver.RSSI = -88, Receiver.RSSI'Image);
         Pass (100);
         Before := Link.Sent - Link.Delivered;
         declare
            Heard  : constant Natural := Link.Replies_Heard;
            Missed : constant Natural := Link.Replies_Missed;
            Order  : constant Natural := Link.Out_Of_Sequence;
            Again  : constant Natural := Link.Asked_Again;
         begin
            Run_For (5_000, Count);
            Check ("5 s: every packet arrives",
                   Link.Sent - Link.Delivered = Before
                   and then Count (Receiver.New_Channels) in 554 .. 557,
                   Count (Receiver.New_Channels)'Image);
            Check ("5 s: each is answered, when and where it is listened for",
                   Link.Replies_Missed = Missed
                   and then Link.Replies_Heard - Heard in 554 .. 557,
                   Natural'Image (Link.Replies_Heard - Heard) & " heard,"
                   & Natural'Image (Link.Replies_Missed - Missed) & " missed");
            Check ("5 s: the sequence numbers fit",
                   Link.Out_Of_Sequence = Order and then Link.Asked_Again = Again,
                   Natural'Image (Link.Out_Of_Sequence - Order)
                   & Natural'Image (Link.Asked_Again - Again));
         end;
         Check ("telemetry: signal strength 44", Link.Last_RSSI = 44,
                Link.Last_RSSI'Image);
         Receiver.Set_Analogue (50, 0);
         Pass (50);
         Check ("telemetry: 5.0 V", Link.Last_Voltage = 50,
                Link.Last_Voltage'Image);
         Check ("every hop used its own calibration",
                Link.Uncalibrated_Hops = 0, Link.Uncalibrated_Hops'Image);
         Check ("never reads more than there is", Link.Underflows = 0,
                Link.Underflows'Image);

         --  On a fast bus the reply is ready long before the transmitter is.
         Link.Set_Byte_Time (2);
         Before := Link.Replies_Missed;
         Pass (500);
         Check ("a fast bus: no reply comes too early",
                Link.Replies_Missed = Before);
         Link.Set_Byte_Time (25);

         --  Interference, in both directions.
         Link.Lose (60);
         Before := Link.Replies_Heard + Link.Replies_Missed;
         Run_For (540, Count);
         Check ("60 lost packets: no signal loss reported, nothing sent",
                Count (Receiver.Signal_Lost) = 0
                and then Link.Replies_Heard + Link.Replies_Missed <= Before + 1);
         Before := Link.Sent - Link.Delivered;
         Run_For (1_000, Count);
         Check ("... and still hopping in step afterwards",
                Link.Sent - Link.Delivered <= Before + 1
                and then Count (Receiver.New_Channels) in 110 .. 112,
                Count (Receiver.New_Channels)'Image);
         Link.Set_Values ((others => 1));
         Link.Spoil (10);
         Pass (2);                    --  the packet before may not be told of
         Run_For (80, Count);
         Check ("spoiled packets are not used",
                Count (Receiver.New_Channels) = 0 and then Shows (0));
         Link.Set_Values (Moved);
         Before := Link.Asked_Again + Link.Out_Of_Sequence;
         Link.Deafen (7);
         Pass (500);
         Check ("lost replies: the numbers still fit",
                Link.Asked_Again + Link.Out_Of_Sequence = Before);

         --  What is not for this receiver, or not for now.
         Link.Set_Values ((others => 1));
         Link.Set_Flag (16#10#);
         Run_For (500, Count);
         Check ("values for a failsafe are not put out",
                Count (Receiver.New_Channels) = 0 and then Shows (0)
                and then Receiver.Is_Locked);
         Link.Set_Flag (0);
         Link.Set_Receiver_Number (6);
         Run_For (2_000, Count);
         Check ("another receiver number: no signal",
                Count (Receiver.New_Channels) = 0
                and then Count (Receiver.Signal_Lost) = 1);
         Link.Set_Receiver_Number (5);
         Link.Set_Values (Moved);
         Run_For (3_000, Count, Receiver.New_Channels);
         Check ("... the right one again: found", Receiver.Is_Locked);

         --  Sixteen channels: the lower ones in every second packet.
         Link.Set_Sixteen (True);
         Pass (20);
         Run_For (1_000, Count);
         Check ("16 channels: puts out 1 to 8",
                Shows (0) and then Count (Receiver.New_Channels) in 54 .. 57,
                Count (Receiver.New_Channels)'Image);

         declare
            All_Of : constant FrSky.Reception := Receiver.Current_Reception;
         begin
            Check ("... and a serial output gets all 16",
                   All_Of.Sixteen
                   and then not All_Of.In_Failsafe
                   and then not All_Of.Frame_Lost
                   and then (for all C in FrSky.Channel =>
                               Natural (All_Of.Values (FrSky.Lower) (C))
                                 = Shown (Moved (Integer (C)))
                               and then
                               Natural (All_Of.Values (FrSky.Upper) (C))
                                 = Shown (Moved (8 + Integer (C)))));
         end;
         Link.Lose (3);
         Before := 0;
         for I in 1 .. 5 loop                  --  slots
            Pass (9);
            Before := Before
              + Boolean'Pos (Receiver.Current_Reception.Frame_Lost);
         end loop;
         Check ("... three lost packets, of three slots",
                Before = 3 and then not Receiver.Current_Reception.Frame_Lost,
                Before'Image);
         Link.Lose (60);
         Run_For (540, Count);
         Check ("... 60 lost packets: no signal loss reported",
                Count (Receiver.Signal_Lost) = 0);
         Pass (100);

         --  The user changes the range in flight, without binding again.
         Link.Set_Sixteen (False);
         Run_For (1_100, Count);
         Check ("... now 8 without a new binding: no gap in 1 to 8",
                Count (Receiver.Signal_Lost) = 0 and then Shows (0)
                and then Count (Receiver.New_Channels) in 120 .. 123,
                Count (Receiver.New_Channels)'Image);
         Check ("... and it is noticed",
                not Receiver.Hears_Sixteen
                and then not Receiver.Current_Reception.In_Failsafe);
         Link.Set_Sixteen (True);
         Pass (50);
         Check ("... 16 again: noticed at once", Receiver.Hears_Sixteen);

         --  12 channels, as OpenTX sends them: upper and lower values in one
         --  packet.
         Link.Set_Upper (4);
         Link.Set_Values (Other);
         Run_For (1_100, Count);
         Check ("... 12 channels: all of them right",
                Count (Receiver.Signal_Lost) = 0
                and then (for all C in FrSky.Channel =>
                            Natural (Receiver.Current_Reception.Values
                                       (FrSky.Lower) (C))
                              = Shown (Other (Integer (C))))
                and then (for all C in FrSky.Channel =>
                            Natural (Receiver.Current_Reception.Values
                                       (FrSky.Upper) (C))
                              = Shown (if Integer (C) <= 4
                                       then Other (8 + Integer (C))
                                       else Moved (8 + Integer (C)))));
         Check ("... more than 8, that is", Receiver.Hears_Sixteen);
         Link.Set_Values (Moved);
         Check_By_Place;

         Link.Transmit (Link.Off);
         Start := Link.Time;
         Run_For (3_000, Count, Receiver.Signal_Lost);
         Check ("transmitter off: reported after 1 s",
                Count (Receiver.Signal_Lost) = 1
                and then Link.Time - Start in 970_000 .. 1_010_000,
                Link.Microseconds'Image (Link.Time - Start));
         Pass (100);
         Check ("... to a serial output, too",
                Receiver.Current_Reception.In_Failsafe
                and then Receiver.Current_Reception.Frame_Lost
                and then not Receiver.Current_Reception.Sixteen);
         Check ("... and no value is left for when it comes back",
                Has (FrSky.Lower, Moved, 0)
                and then Has (FrSky.Upper, Moved, 0));

         --  The transmitter's other choices while binding.
         Bind_To (V, 5, Telemetry_Off => True, Upper => True, Bound => Bound);
         Link.Transmit (Link.Sending);
         Receiver.Start (Receiver.Current_Binding);
         Pass (3_000);
         Run_For (1_000, Count);
         Check ("bound for channels 9 to 16 without telemetry",
                Bound and then Shows (8)
                and then Count (Receiver.New_Channels) in 54 .. 57
                and then Link.Replies_Heard + Link.Replies_Missed = 0,
                Count (Receiver.New_Channels)'Image);
         Link.Set_Sixteen (False);
         Run_For (2_000, Count);
         Check ("... the transmitter now sends 1 to 8 only: signal loss, once",
                Count (Receiver.New_Channels) <= 1
                and then Count (Receiver.Signal_Lost) = 1
                and then Receiver.Is_Locked);
         Link.Set_Sixteen (True);
         Run_For (100, Count);
         Check ("... 1 to 16 again: values again",
                Count (Receiver.New_Channels) in 4 .. 6);
         Check_Upper_By_Place;
      end Check_Variant;

      --  The transmitter's user stops while the packets are being collected,
      --  and goes on with another variant.
      procedure Check_Change_Of_Mind is
         Count : Tally;
         Bound : Boolean;
         Takes : Link.Microseconds;
      begin
         Link.Transmit (Link.Off);
         Bind_To (Link.LBT_1, 5, False, False, Bound);
         --  Once more, but not quite to the end: ten packets in 90 ms are the
         --  last thing.
         Takes := Link.Time;
         Bind_To (Link.LBT_1, 5, False, False, Bound);
         Takes := (Link.Time - Takes) / 1_000;
         Link.Transmit (Link.Binding);
         Receiver.Start_Binding;
         Run_For (Takes - 40, Count, Receiver.Bound);
         Bound := Count (Receiver.Bound) = 0;
         Link.Transmit (Link.Off);
         Pass (500);
         Link.Set_Variant (Link.FCC_2);
         Link.Transmit (Link.Binding);
         Run_For (15_000, Count, Receiver.Bound);
         Check (With_Protocol & "binding, broken off and begun in another way",
                Bound and then Count (Receiver.Bound) = 1
                and then As_D16 (Receiver.Current_Binding.Details).Speaks
                         = D16.V2,
                Count (Receiver.Bound)'Image);
      end Check_Change_Of_Mind;

   begin
      for V in Link.Variant loop
         Check_Variant (V);
      end loop;
      Check_Change_Of_Mind;
   end Check_Radio_Link;

   function Itself (D : D16.Details) return D16.Details is (D);
   function Part (D : FrSky.Auto.Details) return D16.Details is (D.As_D16);
   procedure Check_D16 is new Check_Radio_Link
     ("", FrSky.D16.Protocol, Itself);
   procedure Check_Auto is new Check_Radio_Link
     ("Auto, ", FrSky.Auto.Protocol, Part);

   procedure Run (All_Ok : out Boolean) is
   begin
      Check_Packets;
      Check_Hops;
      Check_D16;
      Check_Auto;
      All_Ok := Ok_So_Far;
   end Run;
end D16_Checks;
