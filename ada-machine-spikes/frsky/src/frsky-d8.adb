--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
package body FrSky.D8
  with SPARK_Mode
is

   procedure Take_Piece (A    : in out Assembly;
                         Data : Piece;
                         How  : out Progress) is
   begin
      How := Hopeless;
   end Take_Piece;

   procedure Learn (P    : Packet;
                    S    : Bind_Signal;
                    B    : in out Binding;
                    D    : in out Details;
                    Have : in out Fragment_Set)
   is
      Start : constant Bind_Start := P (Bind_Start'Range);
   begin
      if Bind_Id (Start) /= B.Id then         --  the first one, or another
         B.Id := Bind_Id (Start);              --  transmitter: start over
         Have := (others => False);
      end if;
      Store_Fragment (Start, B.Hops);
      Have (Fragment (Start)) := True;
   end Learn;

   procedure To_Details (F     : Family;
                         I     : Details_Image;
                         D     : out Details;
                         Valid : out Boolean) is
   begin
      D := (null record);
      Valid := F = Family_D8;                  --  nothing is stored
   end To_Details;

   procedure Follow (P : Packet; D : Details; L : in out Link) is
   begin
      L := (Counter => Slot (P), To_Echo => Echo (P));
   end Follow;

   procedure Next_Slot (L : in out Link) is
   begin
      L.Counter := L.Counter + 1;
   end Next_Slot;

   function Raw_Values (P : Packet) return Raw_Channels is
      --  Two groups of four channels: four low bytes, then two bytes with
      --  the upper halves, first channel of a pair in the low nibble.
      function Pair_Low (Low, High : Byte) return Pulse is
        (Pulse (Low) + Pulse (High mod 16) * 256);
      function Pair_High (Low, High : Byte) return Pulse is
        (Pulse (Low) + Pulse (High / 16) * 256);
   begin
      return
        (1 => Pair_Low  (P (7),  P (11)),
         2 => Pair_High (P (8),  P (11)),
         3 => Pair_Low  (P (9),  P (12)),
         4 => Pair_High (P (10), P (12)),
         5 => Pair_Low  (P (13), P (17)),
         6 => Pair_High (P (14), P (17)),
         7 => Pair_Low  (P (15), P (18)),
         8 => Pair_High (P (16), P (18)));
   end Raw_Values;

   procedure Decode (P : Packet; Values : out Channels; Valid : out Boolean)
   is
      Raw : constant Raw_Channels := Raw_Values (P);
   begin
      Values := No_Channels;
      Valid  := (for all V of Raw => V in Servo_Pulse);
      if Valid then
         for C in Channel loop
            Values (C) := Raw (C);
         end loop;
      end if;
   end Decode;

   procedure Take_Channels (P      : Packet;
                            D      : Details;
                            Values : in out Channel_Banks;
                            Fresh  : out Bank_Set)
   is
      New_Values : Channels;
      Valid      : Boolean;
   begin
      Decode (P, New_Values, Valid);
      if Valid then
         Values (Lower) := New_Values;
      end if;
      Fresh := (Lower => Valid, Upper => False);
   end Take_Channels;

   function Telemetry (Id     : Transmitter_Id;
                       A1, A2 : Analogue_Value;
                       RSSI   : RSSI_dBm;
                       Echo   : Telemetry_Counter) return Telemetry_Frame is
     (1      => Telemetry_Frame'Length - 1,
      2      => Byte (Id.A),
      3      => Byte (Id.B),
      4      => Byte (A1),
      5      => Byte (A2),
      6      => Byte (To_Display (RSSI)),
      7      => 0,                             --  bytes of hub data
      8      => Byte (Echo),
      others => 0);

   procedure Make_Reply (Id     : Transmitter_Id;
                         L      : in out Link;
                         RSSI   : RSSI_dBm;
                         A1, A2 : Analogue_Value;
                         Reply  : out Telemetry_Frame;
                         Last   : out Frame_Index) is
   begin
      Reply := Telemetry (Id, A1, A2, RSSI, L.To_Echo);
      Last := Reply'Last;
   end Make_Reply;

end FrSky.D8;
