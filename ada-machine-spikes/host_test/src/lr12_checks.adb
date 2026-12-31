--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with Ada.Text_IO; use Ada.Text_IO;
with Machine; use Machine;
with Machine.Blocking.Generic_SPI_Master, Machine.Blocking.Generic_Delays;
with Machine.GPIO.Generic_Digital_Out, Machine.GPIO.Generic_Digital_In;
with Machine.SPI.Generic_Chip_Select;
with CC2500, FrSky.Receiver, FrSky.Generic_Protocol;
with FrSky.LR12.Protocol, FrSky.Auto.Protocol;
with Mock_LR12_Link;

package body LR12_Checks
  with SPARK_Mode => Off     --  prints; spike 5's Rx_Board proves the receiver
is
   package Link renames Mock_LR12_Link;
   package LR12 renames FrSky.LR12;
   use type Link.Microseconds;
   use type FrSky.Transmitter_Id, FrSky.RSSI_dBm, FrSky.Family;
   use type FrSky.Pulse, FrSky.Bank_Set, FrSky.Channels, FrSky.Progress;
   use type LR12.Details, LR12.Chip_Row, LR12.Receiver_Number;
   use type FrSky.Hop_Index, FrSky.Channel;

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
      Put_Line ((if Ok then "PASS  " else "FAIL  ") & "LR12: " & Name
                & (if Got = "" then "" else ": got" & Got));
      Ok_So_Far := Ok_So_Far and Ok;
   end Check;

   Number : constant := 5;
   Moved  : constant Link.Values :=
     (1_024, 1, 2_046, 2, 512, 1_536, 1_023, 1_807, 100, 200, 300, 400);
   --  1024 raw is 1500 us, 2250 in the receiver's unit.
   function Shown (Raw : Natural) return Natural is (Raw + 1_226);

   --  ---- Without a radio ----

   procedure Check_Code is
      Good : Boolean := True;

      function Weight (V : LR12.Chip_Row) return Natural is
        (if V = 0 then 0 else Natural (V mod 2) + Weight (V / 2));

      Is_One : Boolean;
      Wrong  : LR12.Mismatch;
      Away   : Natural;
   begin
      for Row in LR12.Chip_Row range 0 .. 2 ** 11 - 1 loop
         Away := Weight (Row xor 2#111_0001_0010#);
         --  What is before the eleven chips must not matter.
         for Before in LR12.Chip_Row range 0 .. 31 loop
            LR12.Despread (Row + Before * 2 ** 11, Is_One, Wrong);
            Good := Good and then Is_One = (Away <= 5)
              and then Natural (Wrong) = (if Away <= 5 then Away
                                          else 11 - Away);
         end loop;
      end loop;
      Check ("each row of eleven chips is taken for the nearer bit", Good);
   end Check_Code;

   type Chip_Index is range 0 .. 2_047;
   type Chips is array (Chip_Index) of Boolean;
   function To_Chips (A : Link.On_Air) return Chips is
      R : Chips;
   begin
      for C in Chip_Index loop
         R (C) := A (Integer (C) / 8 + 1) / 2 ** (7 - Integer (C) mod 8) mod 2
                  = 1;
      end loop;
      return R;
   end To_Chips;

   --  Decode from this chip on; noise follows the packet.
   procedure Decode (Air : Chips; From : Chip_Index; P : out LR12.Packet;
                     How : out FrSky.Progress; Pieces : out Natural)
   is
      A    : LR12.Assembly;
      Data : FrSky.Piece;
      At_Chip : Natural := Natural (From);
   begin
      LR12.Start_Packet (A);
      P := (others => 0);
      Pieces := 0;
      loop
         for B of Data loop
            B := 0;
            for K in 1 .. 8 loop
               B := B * 2
                 + (if At_Chip <= Natural (Chip_Index'Last)
                    then Boolean'Pos (Air (Chip_Index (At_Chip)))
                    else Link.Random mod 2);
               At_Chip := At_Chip + 1;
            end loop;
         end loop;
         LR12.Take_Piece (A, Data, How);
         Pieces := Pieces + 1;
         exit when How in FrSky.Complete | FrSky.Hopeless;
      end loop;
      if How in FrSky.Complete then
         P := LR12.To_Packet (A, 16#E0#);
      end if;
   end Decode;

   procedure Check_Packets is
      D    : constant LR12.Details := (Number => Number);
      Air, Bad : Chips;
      P, Same  : LR12.Packet;
      How  : FrSky.Progress;
      Good, Early : Boolean := True;
      N    : Natural;
      L    : LR12.Link;
      V    : FrSky.Channel_Banks := (others => FrSky.No_Channels);
      Fresh : FrSky.Bank_Set;
      Read : LR12.Details;
      Valid : Boolean;
   begin
      Link.Transmit (Link.Off);
      Link.Set_Id (16#D7#, 16#2D#);
      Link.Set_Receiver_Number (Number);
      Link.Set_Twelve (True);
      Link.Set_Values (Moved);
      Link.Transmit (Link.Sending);      --  its first packet: 1 to 6
      Air := To_Chips (Link.Next_Packet);

      --  The chip can find its sync word at the end of every 1 in the
      --  preamble; at least the 4E has to come after it.
      Decode (Air, 0, Same, How, N);
      for Bit in Chip_Index range 0 .. 24 loop
         Decode (Air, 22 * Bit, P, How, N);
         Good := Good and then How in FrSky.Complete and then P = Same
           and then LR12.Is_Intact (P, D);
      end loop;
      Check ("a packet is decoded from wherever in the preamble", Good);
      Good := True;
      for Bit in Chip_Index range 0 .. 40 loop
         for Off in Chip_Index range 1 .. 10 loop
            Decode (Air, 11 * Bit + Off, P, How, N);
            Good := Good and then How in FrSky.Hopeless;
            Early := Early and then N <= 3;
         end loop;
      end loop;
      Check ("... but not between two bits; that is noticed in 1.5 ms",
             Good and then Early);

      Check ("identity and step",
             LR12.Is_Own (P => Same, Id => (16#D7#, 16#2D#), D => D)
             and then not LR12.Is_Own (Same, (16#D7#, 16#2C#), D)
             and then not LR12.Is_Own (Same, (16#D6#, 16#2D#), D));
      LR12.Follow (Same, D, L);
      Check ("... it hops by 29", LR12.Step (L) = 29);
      Good := True;
      for Other in LR12.Receiver_Number loop
         Good := Good
           and then LR12.Is_Intact (Same, (Number => Other))
                    = (Other = Number);
      end loop;
      Check ("intact for receiver number 5 only", Good);

      --  A bit is wrong if six of its chips are.
      Good := True;
      for Bit in Chip_Index range 56 .. 183 loop
         Bad := Air;
         for K in Chip_Index range 0 .. 10 loop
            Bad (11 * Bit + K) := not Bad (11 * Bit + K);
         end loop;
         Decode (Bad, 0, P, How, N);
         Good := Good and then How in FrSky.Complete
           and then not LR12.Is_Intact (P, D);
      end loop;
      Check ("a wrong bit is noticed, wherever", Good);
      --  Five wrong chips in every third bit, elsewhere none
      Bad := Air;
      for Bit in Chip_Index range 0 .. 183 loop
         if Bit mod 3 = 0 then
            for K in Chip_Index range 3 .. 7 loop
               Bad (11 * Bit + K) := not Bad (11 * Bit + K);
            end loop;
         end if;
      end loop;
      Decode (Bad, 0, P, How, N);
      Check ("five of eleven chips may be wrong",
             How in FrSky.Complete and then P = Same);
      Good := True;
      N := 0;
      for Try in 1 .. 200 loop
         Bad := Air;
         for C of Bad loop
            if Link.Random < 13 then                             --  5 %
               C := not C;
            end if;
         end loop;
         declare
            Unused : Natural;
         begin
            Decode (Bad, 0, P, How, Unused);
         end;
         if How in FrSky.Complete and then P = Same then
            N := N + 1;
         elsif How in FrSky.Complete and then LR12.Is_Intact (P, D) then
            Good := False;
         end if;
      end loop;
      Check ("with 5 % of all chips wrong nearly every packet is right",
             Good and then N >= 198, N'Image & " of 200");

      --  Noise
      declare
         A     : LR12.Assembly;
         Data  : FrSky.Piece;
         Taken, Most, Starts, Completes : Natural := 0;
      begin
         LR12.Start_Packet (A);
         Starts := 1;
         for I in 1 .. 200_000 loop
            for B of Data loop
               B := Link.Random;
            end loop;
            LR12.Take_Piece (A, Data, How);
            Taken := Taken + 1;
            if How in FrSky.Complete | FrSky.Hopeless then
               Most := Integer'Max (Most, Taken);
               Completes := Completes
                 + Boolean'Pos (How in FrSky.Complete);
               Taken := 0;
               Starts := Starts + 1;
               LR12.Start_Packet (A);
            end if;
         end loop;
         Check ("noise is given up, after two pieces on average",
                Completes = 0 and then Starts >= 100_000 and then Most <= 9,
                Starts'Image & " times in 200000 pieces, at most"
                & Most'Image & " at a time");
      end;

      --  Three bits with five wrong chips each may be; not after noise, if
      --  something of that were left.
      Bad := Air;
      for Bit in Chip_Index range 0 .. 2 loop
         for K in Chip_Index range 3 .. 7 loop
            Bad (11 * Bit + K) := not Bad (11 * Bit + K);
         end loop;
      end loop;
      Good := True;
      declare
         A    : LR12.Assembly;
         Data : FrSky.Piece;
      begin
         for Try in 1 .. 50 loop
            LR12.Start_Packet (A);
            loop
               for B of Data loop
                  B := Link.Random;
               end loop;
               LR12.Take_Piece (A, Data, How);
               exit when How in FrSky.Hopeless;
            end loop;
            LR12.Start_Packet (A);
            for Byte_Number in Chip_Index range 0 .. 7 loop
               Data (Data'First + Integer (Byte_Number)) := 0;
               for K in Chip_Index range 0 .. 7 loop
                  Data (Data'First + Integer (Byte_Number)) :=
                    Data (Data'First + Integer (Byte_Number)) * 2
                    + Boolean'Pos (Bad (8 * Byte_Number + K));
               end loop;
            end loop;
            LR12.Take_Piece (A, Data, How);
            Good := Good and then How in FrSky.Incomplete;
         end loop;
      end;
      Check ("noise leaves nothing behind for the next packet", Good);

      --  Values: 7 to 12 in this packet, 1 to 6 in the next.
      LR12.Take_Channels (Same, D, V, Fresh);
      Good := Fresh = (True, True)
        and then (for all C in FrSky.Channel range 1 .. 6 =>
                    V (FrSky.Lower) (C) = FrSky.No_Value);
      Decode (To_Chips (Link.Next_Packet), 0, P, How, N);
      LR12.Take_Channels (P, D, V, Fresh);
      Good := Good
        and then Fresh = (FrSky.Lower => True, FrSky.Upper => False)
        and then (for all C in FrSky.Channel =>
                    Natural (V (FrSky.Lower) (C))
                      = Shown (Moved (Integer (C))))
        and then (for all C in FrSky.Channel range 1 .. 4 =>
                    Natural (V (FrSky.Upper) (C))
                      = Shown (Moved (8 + Integer (C))))
        and then (for all C in FrSky.Channel range 5 .. 8 =>
                    V (FrSky.Upper) (C) = FrSky.No_Value);
      Check ("channels 1 to 8 and 9 to 12, in their banks", Good);
      P (7 .. 15) := (0, 0, 0, 0, 16#08#, 16#80#, 0, 0, 0);
      LR12.Take_Channels (P, D, V, Fresh);
      Check ("0 is no value, and brings none",
             Fresh = (False, False)
             and then V (FrSky.Lower) (1) = FrSky.No_Value
             and then V (FrSky.Upper) (1) = FrSky.No_Value
             and then V (FrSky.Upper) (2) = FrSky.No_Value
             and then Natural (V (FrSky.Lower) (3 + 4)) = Shown (Moved (7))
             and then Natural (V (FrSky.Upper) (3)) = Shown (Moved (11)));

      --  A bind packet has zeros where the identity is in the others.
      Link.Transmit (Link.Binding);
      Decode (To_Chips (Link.Next_Packet), 0, P, How, N);
      Check ("a bind packet is none for operation, nor the other way round",
             How in FrSky.Complete
             and then LR12.Is_Intact (P, (Number => Number + 1))
             and then LR12.Is_Bind_Packet (P, LR12.LR12_Any)
             and then not LR12.Is_Own (P, (0, 0), D)
             and then not LR12.Is_Bind_Packet (Same, LR12.LR12_Any));

      Good := True;
      for N in LR12.Receiver_Number loop
         LR12.To_Details
           (FrSky.Family_LR12, LR12.To_Image ((Number => N)), Read, Valid);
         Good := Good and then Valid and then Read.Number = N;
      end loop;
      Check ("the receiver number survives being stored", Good);
      for B in Byte range 1 .. 255 loop
         LR12.To_Details (FrSky.Family_LR12, (5, B), Read, Valid);
         Good := Good and then not Valid;
      end loop;
      LR12.To_Details (FrSky.Family_D16, (5, 0), Read, Valid);
      Check ("... and nothing else is taken for one", Good and then not Valid);
      Link.Transmit (Link.Off);
   end Check_Packets;

   --  ---- On air ----

   generic
      With_Protocol : String;
      with package Protocol is new FrSky.Generic_Protocol (<>);
      with function As_LR12 (D : Protocol.Details) return LR12.Details;
      Bind_Within : Link.Microseconds;                   --  ms
   procedure Check_Radio_Link;

   procedure Check_Radio_Link is
      package Receiver is new FrSky.Receiver
        (Protocol, Radio, GDO0, Link.Ticks, 1_000, Link.Now);
      use type Receiver.Event;

      type Tally is array (Receiver.Event) of Natural;

      procedure Check (Name : String; Ok : Boolean; Got : String := "") is
      begin
         LR12_Checks.Check (With_Protocol & Name, Ok, Got);
      end Check;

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

      --  Channels 1 to Count are as sent, the others have no value.
      function Has (V : Link.Values; Count : Natural) return Boolean is
        (for all B in FrSky.Bank =>
           (for all C in FrSky.Channel =>
              Natural (Receiver.Current_Reception.Values (B) (C))
                = (if Integer (C) + 8 * FrSky.Bank'Pos (B) > Count then 0
                   else Shown (V (Integer (C) + 8 * FrSky.Bank'Pos (B))))));

      Count  : Tally;
      B      : Protocol.Full_Binding;
      Start  : Link.Microseconds;
      Before : Natural;
      First  : Natural := 0;
      Right  : Boolean := True;
      What   : Receiver.Event;
   begin
      Link.Transmit (Link.Off);
      Link.Power_Up;
      Link.Set_Id (16#D7#, 16#2D#);
      Link.Set_Receiver_Number (Number);
      Link.Set_Audible_Offsets (-40, 10);
      Link.Set_Twelve (True);
      Link.Set_Values (Moved);
      Link.Transmit (Link.Binding);
      Receiver.Start_Binding;
      Start := Link.Time;
      Run_For (30_000, Count, Receiver.Bound);
      B := Receiver.Current_Binding;
      Check ("binds",
             Count (Receiver.Bound) = 1
             and then Link.Time - Start <= Bind_Within * 1_000,
             Link.Microseconds'Image ((Link.Time - Start) / 1_000) & " ms");
      Check ("knows that it is LR12", Receiver.Speaks = FrSky.Family_LR12);
      Check ("learns who, where and what",
             B.Common.Id = (16#D7#, 16#2D#)
             and then As_LR12 (B.Details) = (Number => Number)
             and then (for all I in B.Common.Hops'Range =>
                         Byte (B.Common.Hops (I)) = Link.Hop (Natural (I))));
      Check ("finds the middle of the audible offsets (-15)",
             Integer (B.Common.Offset) in -23 .. -7, B.Common.Offset'Image);

      --  Just bound, and the transmitter still binding: not for it.
      Receiver.Start (B);
      Run_For (3_000, Count);
      Check ("bind packets are no channels",
             Count (Receiver.New_Channels) = 0
             and then not Receiver.Is_Locked);

      Link.Transmit (Link.Sending);
      Receiver.Start (B);
      Start := Link.Time;
      while Link.Time - Start < 3_000_000 loop
         Receiver.Poll (What);
         if What = Receiver.New_Channels then
            if First = 0 then
               for V of Receiver.Current_Channels loop
                  First := First + Boolean'Pos (V /= FrSky.No_Value);
               end loop;
            end if;
            for C in FrSky.Channel loop
               Right := Right
                 and then Natural (Receiver.Current_Channels (C))
                   in 0 | Shown (Moved (Integer (C)));
            end loop;
         end if;
      end loop;
      Check ("finds the transmitter within 3 s", Receiver.Is_Locked);
      Check ("... no channel has a value it was not sent",
             Right and then First in 2 .. 6,
             First'Image & " values in the first packet");
      Check ("has all twelve channels, and no more",
             Has (Moved, 12) and then Receiver.Hears_Sixteen
             and then not Receiver.Current_Reception.In_Failsafe
             and then not Receiver.Current_Reception.Frame_Lost);
      Check ("signal strength (-88 dBm)",
             Receiver.RSSI = -88, Receiver.RSSI'Image);
      Before := Link.Sent;
      Run_For (5_004, Count);
      Check ("5 s: every packet arrives",
             Count (Receiver.New_Channels) = 278
             and then Link.Sent - Before = 278,
             Count (Receiver.New_Channels)'Image & " of"
             & Natural'Image (Link.Sent - Before));

      --  A channel that does not come is not a lost one.
      Link.Move_Stick (1, True);
      Link.Move_Stick (2, True);
      Run_For (5_000, Count);
      Check ("two moving sticks: channels 7 and 8 stay",
             Count (Receiver.Signal_Lost) = 0
             and then Natural (Receiver.Current_Channels (7))
                      = Shown (Moved (7))
             and then Natural (Receiver.Current_Channels (8))
                      = Shown (Moved (8))
             and then Receiver.Hears_Sixteen);
      for C in Link.Place loop
         Link.Move_Stick (C, True);
      end loop;
      Run_For (5_000, Count);
      Check ("all six move for 5 s: no signal loss, no gap in 1 to 8",
             Count (Receiver.Signal_Lost) = 0
             and then Natural (Receiver.Current_Channels (7))
                      = Shown (Moved (7))
             and then Count (Receiver.New_Channels) in 277 .. 279);
      Check ("... but nothing of 9 to 12 for a second: they count as gone",
             not Receiver.Hears_Sixteen
             and then Receiver.Current_Reception.Values (FrSky.Upper)
                      = FrSky.No_Channels);
      for C in Link.Place loop
         Link.Move_Stick (C, False);
      end loop;
      Link.Set_Values (Moved);
      Pass (100);
      Check ("... and are back when a stick rests", Has (Moved, 12));

      --  Interference
      Link.Lose (54);
      Run_For (54 * 18, Count);
      Check ("54 lost packets, 0.97 s: no signal loss",
             Count (Receiver.Signal_Lost) = 0
             and then Receiver.Current_Reception.Frame_Lost);
      Run_For (1_008, Count);
      Check ("... and still in step afterwards",
             Count (Receiver.New_Channels) in 55 .. 57,
             Count (Receiver.New_Channels)'Image);
      Link.Set_Wrong_Chips (30);
      Run_For (5_004, Count);
      Check ("3 % wrong chips: hardly any packet is lost",
             Count (Receiver.New_Channels) >= 270,
             Count (Receiver.New_Channels)'Image & " of 278");
      Check ("... and no value is wrong", Has (Moved, 12));
      Link.Set_Wrong_Chips (0);
      Pass (100);
      Link.Set_Values ((others => 1));
      Link.Displace (20);
      Pass (20);                   --  the packet before has the old values
      Run_For (18 * 18, Count);
      Check ("packets with displaced chips are not used",
             Count (Receiver.New_Channels) = 0 and then Has (Moved, 12),
             Count (Receiver.New_Channels)'Image);
      Run_For (1_008, Count);
      Check ("... and it is in step afterwards",
             Count (Receiver.New_Channels) in 54 .. 57
             and then Has ((others => 1), 12),
             Count (Receiver.New_Channels)'Image);
      Link.Set_Values (Moved);

      --  Another model of the same transmitter
      Link.Set_Receiver_Number (Number + 1);
      Run_For (3_000, Count);
      Check ("another receiver number: no signal, reported once",
             Count (Receiver.New_Channels) <= 1
             and then Count (Receiver.Signal_Lost) = 1);
      Link.Set_Receiver_Number (Number);
      Run_For (4_000, Count, Receiver.New_Channels);
      Check ("... the right one again: found", Receiver.Is_Locked);

      --  Six channels: what is not sent has no value.
      Link.Set_Twelve (False);
      Receiver.Start (B);
      Pass (3_000);
      Run_For (1_008, Count);
      Check ("six channels: no value for 7 and 8, nor for 9 to 12",
             Has (Moved, 6) and then not Receiver.Hears_Sixteen
             and then Count (Receiver.New_Channels) in 55 .. 57);
      Link.Set_Twelve (True);
      Pass (100);
      Check ("... twelve again: there at once", Has (Moved, 12));

      Link.Transmit (Link.Off);
      Start := Link.Time;
      Run_For (3_000, Count, Receiver.Signal_Lost);
      Check ("transmitter off: reported after 1 s",
             Count (Receiver.Signal_Lost) = 1
             and then Link.Time - Start in 970_000 .. 1_010_000,
             Link.Microseconds'Image (Link.Time - Start));
      Pass (100);
      Check ("... to a serial output, too, and no value is left",
             Receiver.Current_Reception.In_Failsafe
             and then not Receiver.Current_Reception.Sixteen
             and then Has (Moved, 0));
      Pass (15_000);                --  sets up the radio anew on the way
      Link.Transmit (Link.Sending);
      Run_For (4_000, Count, Receiver.New_Channels);
      Check ("back after 16 s: found", Receiver.Is_Locked);
      Pass (100);
      Check ("... with the right values", Has (Moved, 12));

      Check ("every hop used its own calibration",
             Link.Uncalibrated = 0, Link.Uncalibrated'Image);
      Check ("the FIFO never overflows", Link.Overflows = 0,
             Link.Overflows'Image);
      Check ("... its last byte is never read while the chip receives",
             Link.Misreadings = 0, Link.Misreadings'Image);
      Check ("never sends, nor has anything to send",
             Link.Transmissions = 0, Link.Transmissions'Image);
      Link.Transmit (Link.Off);
   end Check_Radio_Link;

   function Itself (D : LR12.Details) return LR12.Details is (D);
   function Part (D : FrSky.Auto.Details) return LR12.Details is (D.As_LR12);
   procedure Check_LR12 is new Check_Radio_Link
     ("", FrSky.LR12.Protocol, Itself, 1_500);
   procedure Check_Auto is new Check_Radio_Link
     ("Auto, ", FrSky.Auto.Protocol, Part, 7_100);

   procedure Run (All_Ok : out Boolean) is
   begin
      Check_Code;
      Check_Packets;
      Check_LR12;
      Check_Auto;
      All_Ok := Ok_So_Far;
   end Run;
end LR12_Checks;
