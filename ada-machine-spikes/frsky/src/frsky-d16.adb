--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with Ada.Unchecked_Conversion;
package body FrSky.D16
  with SPARK_Mode
is

   --  ---- Checksum ----

   function Checksum_Of (Data : Byte_Array; From : Checksum := 0)
     return Checksum
   is
      Sum  : Checksum := From;
      T, V : Byte;
   begin
      for B of Data loop
         --  The table entry for T, computed: T * 16#1081# without carries,
         --  reduced.
         T   := Byte (Sum / 256) xor B;
         V   := T xor (T * 16);
         Sum := (Sum * 256) xor (Checksum (V) * 256)
           xor (Checksum (V) * 8) xor Checksum (V / 16);
      end loop;
      return Sum;
   end Checksum_Of;

   function Is_Intact (P : Packet; D : Details) return Boolean is
      Last : constant Packet_Index := Last_Byte (P (1), D);
   begin
      return Last > 1
        and then Checksum_Of (P (4 .. Last - 4))
                 = Checksum (P (Last - 3)) * 256 + Checksum (P (Last - 2));
   end Is_Intact;

   procedure Take_Piece (A    : in out Assembly;
                         Data : Piece;
                         How  : out Progress) is
   begin
      How := Hopeless;
   end Take_Piece;

   --  ---- Binding ----

   subtype Flag is Byte_Array (1 .. 4);
   Set : constant Flag := (16#55#, 16#AA#, 16#5A#, 16#A5#);

   Mask          : constant Byte := 16#A7#;
   Telemetry_Off : constant Byte := 16#40#;
   Upper_Bank    : constant Byte := 16#80#;

   function Version_Of (P : Packet; S : Bind_Signal) return Version is
     (case S is
         when LBT    => (if P (1) = Long_Packet then V1 else V2),
         when FCC_V1 => V1,
         when FCC_V2 => V2);

   function Is_Bind_Packet (P : Packet; S : Bind_Signal) return Boolean is
     (case Version_Of (P, S) is
         when V1 => Is_Bind_Start (P (Bind_Start'Range)),
         when V2 => Address (P (2)) = Bind_Address and then P (3) = 1);

   function Hops_Of (Id : Transmitter_Id; R : Region) return Hop_Table is
      type Id_Number is mod 2 ** 16;
      N      : constant Id_Number := Id_Number (Id.B) * 256 + Id_Number (Id.A);
      subtype Distance is Integer range 1 .. 47;
      Raw    : constant Distance := Integer (N mod 46) + 1;
      By     : constant Distance :=
        (if Raw = 12 or else Raw = 35 then Raw + 1 else Raw);
      First  : constant Integer := Integer (N mod 5);
      Place  : Hop_Index := 0;
      Result : Hop_Table := (others => 0);

      --  Some channels are avoided.
      function Moved (C : Radio_Channel) return Radio_Channel is
        (case R is
            when LBT =>
              (case C is
                  when 0 | 1 | 43 | 44 | 87 | 88 | 129 | 130 | 173 | 174 =>
                     C + 2,
                  when 216 .. 218 => C + 3,
                  when others => C),
            when FCC =>
              (case C is
                  when 3 | 4 | 46 | 47 | 90 | 91 | 133 | 134 | 176 | 177
                     | 220 | 221 => C + 2,
                  when others => C));
   begin
      for H in Hop_Index loop
         Result (H) := Moved (Radio_Channel (5 * Integer (Place) + First));
         Place := Place + Hop_Index'Mod (By);
      end loop;
      return Result;
   end Hops_Of;

   procedure Learn (P    : Packet;
                    S    : Bind_Signal;
                    B    : in out Binding;
                    D    : in out Details;
                    Have : in out Fragment_Set)
   is
      R     : constant Region :=
        (case S is when LBT => LBT, when FCC_V1 | FCC_V2 => FCC);
      Start : constant Bind_Start := P (Bind_Start'Range);
      Flags : Byte;
   begin
      case Version_Of (P, S) is
         when V1 =>
            if Bind_Id (Start) /= B.Id then   --  the first one, or another
               B.Id := Bind_Id (Start);        --  transmitter: start over
               Have := (others => False);
            end if;
            Store_Fragment (Start, B.Hops);
            Have (Fragment (Start)) := True;
            D := (Made_For  => R,
                  Speaks    => V1,
                  Number    => Receiver_Number (P (13)),
                  Outputs   => (if P (18 .. 21) = Set then Upper else Lower),
                  Telemetry => P (14 .. 17) /= Set);
         when V2 =>
            Flags := P (8) xor Mask;
            B.Id := (A => Address (P (4) xor Mask),
                     B => Address (P (5) xor Mask));
            B.Hops := Hops_Of (B.Id, R);
            D := (Made_For  => R,
                  Speaks    => V2,
                  Number    => Receiver_Number (P (7) xor Mask),
                  Outputs   => (if (Flags and Upper_Bank) /= 0 then Upper
                                else Lower),
                  Telemetry => (Flags and Telemetry_Off) = 0);
            Have := (others => True);
      end case;
   end Learn;

   --  ---- Storage ----

   function To_Byte is new Ada.Unchecked_Conversion (Stored_Variant, Byte);
   function To_Variant is new Ada.Unchecked_Conversion (Byte, Stored_Variant);

   function To_Image (D : Details) return Details_Image is
     (1 => To_Byte (Stored_Variant'(Made_For  => D.Made_For,
                                    Speaks    => D.Speaks,
                                    Outputs   => D.Outputs,
                                    Telemetry => D.Telemetry,
                                    Unused    => 0)),
      2 => Byte (D.Number));

   procedure To_Details (F     : Family;
                         I     : Details_Image;
                         D     : out Details;
                         Valid : out Boolean)
   is
      V : constant Stored_Variant := To_Variant (I (1));
   begin
      D := (Made_For  => V.Made_For,
            Speaks    => V.Speaks,
            Outputs   => V.Outputs,
            Telemetry => V.Telemetry,
            Number    => Receiver_Number (I (2)));
      Valid := F = Family_D16 and then V.Unused = 0;
   end To_Details;

   --  ---- In operation ----

   function Sequence_Of is new Ada.Unchecked_Conversion (Byte, Sequence);
   function Byte_Of is new Ada.Unchecked_Conversion (Sequence, Byte);
   function To_Sequence (B : Byte) return Sequence is (Sequence_Of (B));
   function To_Byte (S : Sequence) return Byte is (Byte_Of (S));

   procedure Follow (P : Packet; D : Details; L : in out Link) is
   begin
      L.Step := Hop_Index'Mod
        (Integer (P (5) / 64) + 4 * Integer (P (6) mod 64));
      L.Id_C := P (4);
      L.Received := To_Sequence (P (22));
   end Follow;

   --  1024 and 2250 both mean 1500 us.
   Zero_Is : constant Pulse := 1_226;

   Failsafe_Setting : constant Byte := 16#10#;
   function Has_Setting (P : Packet) return Boolean is
     ((P (8) and Failsafe_Setting) /= 0);
   function Place_Of_Setting (P : Packet) return Channel is
     (Channel (P (8) / 2 mod 8 + 1));

   procedure Take_Channels (P      : Packet;
                            D      : Details;
                            Values : in out Channel_Banks;
                            Fresh  : out Bank_Set)
   is
      Skips : constant Boolean := Has_Setting (P);
      Place : constant Channel := Place_Of_Setting (P);

      --  Value: 12 bits; the highest tells the bank. The others are 0 if
      --  there is no such channel.
      procedure Take (C : Channel; High, Low : Byte)
        with Pre => High < 16;

      procedure Take (C : Channel; High, Low : Byte) is
         From : constant Bank := (if High >= 8 then Upper else Lower);
         Raw  : constant Pulse := Pulse (High mod 8) * 256 + Pulse (Low);
      begin
         if Skips and then C = Place then
            null;
         elsif Raw = 0 then
            Values (From) (C) := No_Value;
         else
            Values (From) (C) := Zero_Is + Raw;
            Fresh (From) := True;
         end if;
      end Take;
   begin
      Fresh := (others => False);
      --  Three bytes carry a pair of channels.
      for Pair in 0 .. 3 loop
         declare
            First  : constant Byte := P (10 + 3 * Pair);
            Second : constant Byte := P (11 + 3 * Pair);
            Third  : constant Byte := P (12 + 3 * Pair);
         begin
            Take (Channel (2 * Pair + 1), Second mod 16, First);
            Take (Channel (2 * Pair + 2),
                  Third / 16, Third * 16 + Second / 16);
         end;
      end loop;
   end Take_Channels;

   procedure Take_Failsafe (P     : Packet;
                            D     : Details;
                            Found : in out Failsafe.Collections;
                            Fresh : in out Bank_Set)
   is
      type Twelve_Bits is mod 2 ** 12;
      Place : constant Channel := Place_Of_Setting (P);
      First : constant Packet_Index := 10 + 3 * (Integer (Place - 1) / 2);
      Value : constant Twelve_Bits :=
        (if Place mod 2 = 1
         then Twelve_Bits (P (First + 1) mod 16) * 256
              + Twelve_Bits (P (First))
         else Twelve_Bits (P (First + 2)) * 16
              + Twelve_Bits (P (First + 1) / 16));
      From  : constant Bank := (if Value >= 2_048 then Upper else Lower);
      Raw   : constant Pulse := Pulse (Value mod 2_048);
   begin
      if Has_Setting (P) then
         Failsafe.Add
           (Found (From), Place,
            (case Raw is
                when 0      => Failsafe.No_Pulses,
                when 2_047  => Failsafe.Hold_Last,
                when others => Zero_Is + Raw));
         Fresh (From) := True;
      end if;
   end Take_Failsafe;

   --  ---- Telemetry ----

   procedure Make_Reply (Id     : Transmitter_Id;
                         L      : in out Link;
                         RSSI   : RSSI_dBm;
                         A1, A2 : Analogue_Value;
                         Reply  : out Telemetry_Frame;
                         Last   : out Frame_Index)
   is
      Sum : Checksum;
   begin
      Reply :=
        (1      => Telemetry_Frame'Length - 1,
         2      => Byte (Id.A),
         3      => Byte (Id.B),
         4      => L.Id_C,
         5      => (if L.Send_RSSI then 16#80# + Byte (To_Display (RSSI))
                    else Byte (Analogue_Value'Min (A1, 127))),
         6      => To_Byte (Answer (L.Received)),
         others => 0);
      Sum := Checksum_Of (Reply (4 .. 13));
      Reply (14) := Byte (Sum / 256);
      Reply (15) := Byte (Sum mod 256);
      L.Send_RSSI := not L.Send_RSSI;
      Last := Reply'Last;
   end Make_Reply;

   --  ---- Radio ----

   --  PKTCTRL1: append status, check ADDR. PKTCTRL0: 16#04# is the chip's
   --  own checksum, which only version 2 sends and expects.
   Modem_LBT_V1 : constant Modem_Settings :=
     (PKTLEN   => 16#23#, PKTCTRL1 => 16#05#, PKTCTRL0 => 16#01#,
      FSCTRL1  => 16#08#, FREQ1    => 16#80#, FREQ0    => 16#00#,
      MDMCFG4  => 16#7B#, MDMCFG3  => 16#F8#, MDMCFG2  => 16#03#,
      DEVIATN  => 16#53#, others => <>);
   Modem_FCC_V1 : constant Modem_Settings :=
     (PKTLEN   => 16#1E#, PKTCTRL1 => 16#05#, PKTCTRL0 => 16#01#,
      FSCTRL1  => 16#0A#, FREQ1    => 16#76#, FREQ0    => 16#27#,
      MDMCFG4  => 16#7B#, MDMCFG3  => 16#61#, MDMCFG2  => 16#13#,
      DEVIATN  => 16#51#, others => <>);

   function Modem (D : Details) return Modem_Settings is
      M : Modem_Settings :=
        (case D.Made_For is
            when LBT => Modem_LBT_V1,
            when FCC => Modem_FCC_V1);
   begin
      if D.Speaks = V2 then
         M.PKTCTRL0 := 16#05#;
         if D.Made_For = FCC then
            M.MDMCFG3 := 16#84#;
         end if;
      end if;
      return M;
   end Modem;

   --  For LBT without the chip's checksum: this hears version 2 as well, and
   --  the protocol's own checksum is in every packet.
   function Modem_To_Bind (S : Bind_Signal) return Modem_Settings is
     (case S is
         when LBT    => Modem_LBT_V1,
         when FCC_V1 => Modem_FCC_V1,
         when FCC_V2 => Modem ((Made_For => FCC, Speaks => V2, others => <>)));

end FrSky.D16;
