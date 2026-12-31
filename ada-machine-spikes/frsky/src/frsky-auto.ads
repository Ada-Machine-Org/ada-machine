--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  FrSky.Auto -- D8 and D16 in one: binding finds out which of them the
--  transmitter speaks, and from then on this is that protocol. The binding
--  is stored as the protocol itself stores it, so what FrSky.D8 or FrSky.D16
--  has stored is good here, and the other way round.
--
--  Nothing is decided here but who is asked. Details and Link have room for
--  either protocol and say whose they are.
with FrSky.D8, FrSky.D16, FrSky.Failsafe;
package FrSky.Auto
  with Pure, SPARK_Mode
is
   type Details is record
      Speaks : Family := Family_D8;
      As_D16 : D16.Details;                    --  if it is D16
   end record;
   function Family_Of (D : Details) return Family is (D.Speaks);

   --  ---- Packets ----

   subtype Packet_Index is D16.Packet_Index;   --  D8's are shorter
   subtype Packet is Byte_Array (Packet_Index);

   function Last_Byte (Length : Byte; D : Details) return Packet_Index is
     (case D.Speaks is
         when Family_D8  => D8.Last_Byte (Length, (null record)),
         when Family_D16 => D16.Last_Byte (Length, D.As_D16));
   function Is_Intact (P : Packet; D : Details) return Boolean is
     (case D.Speaks is
         when Family_D8  =>
            D8.Is_Intact (P (D8.Packet_Index), (null record)),
         when Family_D16 => D16.Is_Intact (P, D.As_D16));
   function Raw_Signal (P : Packet; D : Details) return Raw_Signal_Strength is
     (case D.Speaks is
         when Family_D8  =>
            D8.Raw_Signal (P (D8.Packet_Index), (null record)),
         when Family_D16 => D16.Raw_Signal (P, D.As_D16));

   --  Of either protocol, a whole packet fits into the chip's FIFO.
   function In_Pieces (D : Details) return Boolean is (False);
   type Assembly is null record;
   procedure Start_Packet (A : in out Assembly) is null;
   procedure Take_Piece (A    : in out Assembly;
                         Data : Piece;
                         How  : out Progress);
   function To_Packet (A : Assembly; Signal : Raw_Signal_Strength)
     return Packet is (others => 0);

   --  ---- While binding ----

   type Bind_Signal is (D8_Any, D16_LBT, D16_FCC_V1, D16_FCC_V2);
   subtype D16_Signal is Bind_Signal range D16_LBT .. D16_FCC_V2;
   function To_D16 (S : D16_Signal) return D16.Bind_Signal is
     (case S is
         when D16_LBT    => D16.LBT,
         when D16_FCC_V1 => D16.FCC_V1,
         when D16_FCC_V2 => D16.FCC_V2);

   function Modem_To_Bind (S : Bind_Signal) return Modem_Settings is
     (case S is
         when D8_Any     => D8.Modem_To_Bind (D8.D8_Any),
         when D16_Signal => D16.Modem_To_Bind (To_D16 (S)));
   function Tuning (S : Bind_Signal) return Tuning_Plan is
     (case S is
         when D8_Any     => D8.Tuning (D8.D8_Any),
         when D16_Signal => D16.Tuning (To_D16 (S)));
   function Expected (S : Bind_Signal) return Details is
     (case S is
         when D8_Any     => (Speaks => Family_D8, As_D16 => <>),
         when D16_Signal => (Speaks => Family_D16,
                             As_D16 => D16.Expected (To_D16 (S))));
   function Is_Bind_Packet (P : Packet; S : Bind_Signal) return Boolean is
     (case S is
         when D8_Any     =>
            D8.Is_Bind_Packet (P (D8.Packet_Index), D8.D8_Any),
         when D16_Signal => D16.Is_Bind_Packet (P, To_D16 (S)));
   procedure Learn (P    : Packet;
                    S    : Bind_Signal;
                    B    : in out Binding;
                    D    : in out Details;
                    Have : in out Fragment_Set)
     with Pre => Is_Bind_Packet (P, S);

   function Stored_Details (F : Family) return Details_Count is
     (case F is
         when Family_D8  => D8.Stored_Details (F),
         when Family_D16 => D16.Stored_Details (F));
   function To_Image (D : Details) return Details_Image is
     (case D.Speaks is
         when Family_D8  => D8.To_Image ((null record)),
         when Family_D16 => D16.To_Image (D.As_D16));
   procedure To_Details (F     : Family;
                         I     : Details_Image;
                         D     : out Details;
                         Valid : out Boolean);

   --  ---- In operation ----

   function Modem (D : Details) return Modem_Settings is
     (case D.Speaks is
         when Family_D8  => D8.Modem ((null record)),
         when Family_D16 => D16.Modem (D.As_D16));
   function Is_Own (P : Packet; Id : Transmitter_Id; D : Details)
     return Boolean is
     (case D.Speaks is
         when Family_D8  =>
            D8.Is_Own (P (D8.Packet_Index), Id, (null record)),
         when Family_D16 => D16.Is_Own (P, Id, D.As_D16));

   type Link is record
      Speaks : Family := Family_D8;            --  since Follow
      As_D8  : D8.Link;
      As_D16 : D16.Link;
   end record;
   procedure Follow (P : Packet; D : Details; L : in out Link);
   procedure Next_Slot (L : in out Link);
   function Step (L : Link) return Hop_Index is
     (case L.Speaks is
         when Family_D8  => D8.Step (L.As_D8),
         when Family_D16 => D16.Step (L.As_D16));
   function Slot_Time (D : Details) return Microseconds is
     (case D.Speaks is
         when Family_D8  => D8.Slot_Time ((null record)),
         when Family_D16 => D16.Slot_Time (D.As_D16));

   procedure Take_Channels (P      : Packet;
                            D      : Details;
                            Values : in out Channel_Banks;
                            Fresh  : out Bank_Set);
   procedure Take_Failsafe (P     : Packet;
                            D     : Details;
                            Found : in out Failsafe.Collections;
                            Fresh : in out Bank_Set);      --  D16 only
   function Outputs (D : Details) return Bank is
     (case D.Speaks is
         when Family_D8  => D8.Outputs ((null record)),
         when Family_D16 => D16.Outputs (D.As_D16));

   --  ---- Telemetry ----

   function Own_Slots (D : Details) return Boolean is
     (case D.Speaks is
         when Family_D8  => D8.Own_Slots ((null record)),
         when Family_D16 => D16.Own_Slots (D.As_D16));
   function Is_Reply_Slot (L : Link) return Boolean is
     (case L.Speaks is
         when Family_D8  => D8.Is_Reply_Slot (L.As_D8),
         when Family_D16 => D16.Is_Reply_Slot (L.As_D16));
   function Wants_Reply (D : Details) return Boolean is
     (case D.Speaks is
         when Family_D8  => D8.Wants_Reply ((null record)),
         when Family_D16 => D16.Wants_Reply (D.As_D16));
   function Reply_After (D : Details) return Microseconds is
     (case D.Speaks is
         when Family_D8  => D8.Reply_After ((null record)),
         when Family_D16 => D16.Reply_After (D.As_D16));
   function Listen_After (D : Details) return Microseconds is
     (case D.Speaks is
         when Family_D8  => D8.Listen_After ((null record)),
         when Family_D16 => D16.Listen_After (D.As_D16));
   function Grace (D : Details) return Microseconds is
     (case D.Speaks is
         when Family_D8  => D8.Grace ((null record)),
         when Family_D16 => D16.Grace (D.As_D16));
   function A1_Is_Voltage (D : Details) return Boolean is
     (case D.Speaks is
         when Family_D8  => D8.A1_Is_Voltage ((null record)),
         when Family_D16 => D16.A1_Is_Voltage (D.As_D16));

   subtype Frame_Index is D8.Frame_Index;      --  D16's are shorter
   subtype Telemetry_Frame is Byte_Array (Frame_Index);
   procedure Make_Reply (Id     : Transmitter_Id;
                         L      : in out Link;
                         RSSI   : RSSI_dBm;
                         A1, A2 : Analogue_Value;
                         Reply  : out Telemetry_Frame;
                         Last   : out Frame_Index);
end FrSky.Auto;
