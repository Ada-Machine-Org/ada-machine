--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  FrSky.LR12 -- the packets of FrSky's LR12 mode (12 channels, long range,
--  made for the L9R receiver), as a receiver sees them. Pure computation: no
--  radio, no clock, no state, so it is proved and tested on the host.
--  FrSky.Receiver is the state machine that uses it, through
--  FrSky.LR12.Protocol.
--
--  Protocol, as published by the DIY-Multiprotocol-TX-Module project, and as
--  measured with an X-Lite (EU firmware); this is an implementation of its
--  own:
--
--    * A packet of six channels every 18 ms. It is on air for 16.2 ms, nearly
--      all of that time.
--    * The transmitter hops as with D16: each packet says how far.
--    * Every bit is sent as eleven chips, at 125,000 chips a second. A bit
--      can still be told if some of its chips are wrong: that makes the
--      range. The chip knows nothing of it, so the chips are read while they
--      arrive, and despread here.
--    * There is no telemetry. This receiver never sends.
--
--  D16 of a transmitter sold in the EU differs from that of the rest of the
--  world. LR12 does not, except for the hop table, and binding tells that.
package FrSky.LR12
  with Pure, SPARK_Mode
is
   --  A packet with the signal strength behind it. The numbers are those of
   --  the array elements; protocol descriptions count from 0.
   --
   --  In operation:
   --
   --     1    2    3    4    5    6    7               15   16   17   18
   --  +----+----+----+----+----+----+----+--- ~~~~~ ---+----+----+----+
   --  | 4E | A  | B  | C  |step/hop |    6 channels    |checksum |RSSI|
   --  +----+----+----+----+----+----+----+--- ~~~~~ ---+----+----+----+
   --                                     /              \
   --                                    | nL |mH nH| mL  | ... three times
   --
   --  While binding:
   --
   --     1    2     4    5    6    7    8        12   13   14   15   16
   --  +----+--- ~ ---+----+----+----+--- ~~~~~ ---+----+----+----+--- ~~~
   --  | 4E |    0    | A  | B  | N  |   5 hops    | C  | No | 0  |checksum ...
   --  +----+--- ~ ---+----+----+----+--- ~~~~~ ---+----+----+----+--- ~~~
   --
   --  A, B      the transmitter's identity
   --  C         a third part of it, or a version; not used here
   --  step/hop  in 5, bits 5 .. 0: index of this packet's hop table entry;
   --            6 and bits 7, 6 of 5: how many entries further the next is
   --  nL, nH    channel n: the lower and the upper bits of its 12; of the
   --            two in one byte, the one on the left is in bits 7 .. 4
   --  N, hops   as in FrSky.Bind_Start
   --  No        the receiver number that is set in the transmitter's model
   --  checksum  of 2 .. 15, high byte first: D16's, but beginning with the
   --            receiver number, or with 0 while binding
   --  RSSI      signal strength, as the chip encodes it; not from the packet
   subtype Packet_Index is Positive range 1 .. 18;
   subtype Packet is Byte_Array (Packet_Index);
   Head : constant Byte := 16#4E#;

   type Receiver_Number is range 0 .. 255 with Size => 8;
   type Details is record
      Number : Receiver_Number := 0;
   end record;
   function Family_Of (D : Details) return Family is (Family_LR12);

   function Is_For_Binding (P : Packet) return Boolean is
     (P (2) = 0 and then P (3) = 0 and then P (4) = 0);
   --  With the right receiver number too, which is only in the checksum: a
   --  transmitter whose other model is selected does not move this one's
   --  servos.
   function Is_Intact (P : Packet; D : Details) return Boolean;
   function Raw_Signal (P : Packet; D : Details) return Raw_Signal_Strength is
     (P (18));

   --  The packets come in pieces, never as a whole.
   function Last_Byte (Length : Byte; D : Details) return Packet_Index is (1);
   function In_Pieces (D : Details) return Boolean is (True);

   --  ---- Chips to bits ----

   --  A 1 is sent as 11100010010, a Barker code: moved by a chip or more, it
   --  differs from itself, and from its opposite, in five or six places. A 0
   --  is the opposite. A byte's lowest bit comes first.
   --
   --  The chip is set to take 01101111 00010010 for a sync word: a 0 and a 1
   --  without the first six chips. A packet begins with 48 bits, 0 and 1 in
   --  turn, so there are many, and each ends with a bit; the first chip that
   --  the receiver reads is the first one of the next bit. One wrong chip is
   --  allowed. Noise looks like that about 30 times a second.
   --
   --  Mismatch: how many chips of a bit are wrong. Doubt sums that up, less
   --  what a bit may have: with a packet it stays near 0, with noise, 4 a
   --  bit, it grows. So noise is given up after some six bits.
   Chips_Per_Bit : constant := 11;
   type Chip_Row is mod 2 ** 16;               --  bit 0 is the latest one
   One : constant Chip_Row := 2#111_0001_0010#;
   type Mismatch is range 0 .. Chips_Per_Bit / 2 with Size => 8;
   Usual     : constant := 2;
   Most      : constant := 12;
   type Doubt is range 0 .. Most with Size => 8;

   --  Row: a bit's eleven chips; what is before them does not matter.
   procedure Despread (Row : Chip_Row; Is_One : out Boolean;
                       Wrong : out Mismatch);

   --  A packet on its way.
   type Assembly is private;
   procedure Start_Packet (A : in out Assembly);
   procedure Take_Piece (A    : in out Assembly;
                         Data : Piece;
                         How  : out Progress);
   function To_Packet (A : Assembly; Signal : Raw_Signal_Strength)
     return Packet
     with Post => To_Packet'Result (1) = Head
                  and then To_Packet'Result (18) = Signal;

   --  ---- While binding ----

   type Bind_Signal is (LR12_Any);     --  one setting of the radio hears all
   function Bind_Part (P : Packet) return Bind_Start is
     (1       => 0, 2 => Byte (Bind_Address), 3 => 1,
      4       => P (5), 5 => P (6), 6 => P (7),
      7       => P (8), 8 => P (9), 9 => P (10), 10 => P (11), 11 => P (12));
   function Is_Bind_Packet (P : Packet; S : Bind_Signal) return Boolean is
     (Is_For_Binding (P) and then P (15) = 0
      and then Is_Bind_Start (Bind_Part (P)));
   function Expected (S : Bind_Signal) return Details is ((others => <>));
   --  A packet every 18 ms, of which nearly all has to be heard. The radio's
   --  filter lets through 50 kHz more than the signal needs, on either side:
   --  thirty offsets.
   function Tuning (S : Bind_Signal) return Tuning_Plan is
     ((Step => 16, Time => 37_000));
   procedure Learn (P    : Packet;
                    S    : Bind_Signal;
                    B    : in out Binding;
                    D    : in out Details;
                    Have : in out Fragment_Set)
     with Pre => Is_Bind_Packet (P, S);

   --  As stored: the receiver number, and 0. Never in the old format.
   function Stored_Details (F : Family) return Details_Count is (2);
   function To_Image (D : Details) return Details_Image is
     (1 => Byte (D.Number), 2 => 0);
   procedure To_Details (F     : Family;
                         I     : Details_Image;
                         D     : out Details;
                         Valid : out Boolean)
     with Post => (if Valid then To_Image (D) = I);

   --  ---- In operation ----

   function Is_Own (P : Packet; Id : Transmitter_Id; D : Details)
     return Boolean is
     (not Is_For_Binding (P)
      and then Address (P (2)) = Id.A and then Address (P (3)) = Id.B);

   type Link is record
      Step : Hop_Index := 1;
   end record;
   procedure Follow (P : Packet; D : Details; L : in out Link);
   procedure Next_Slot (L : in out Link) is null;
   function Step (L : Link) return Hop_Index is (L.Step);
   function Slot_Time (D : Details) return Microseconds is (18_000);

   --  Values as D16's, 1024 is 1500 us, and 0 is taken for "no such channel"
   --  here as well. Each of the six places says by itself whether its value is
   --  of the channel with the place's number, or of that number and six. So
   --  the lower bank gets channels 1 to 8, and the upper one 9 to 12.
   --
   --  Seen from an X-Lite: a place alternates between its two channels, so
   --  that each comes every 36 ms. But a lower one that has changed goes
   --  first, and then comes with every packet; its partner, 7 to 12, has to
   --  wait for as long as the stick moves. Up to 0.52 s were seen. So a
   --  channel that does not come is not lost, and keeps its last value.
   --
   --  Whether a transmitter can send failsafe values, and how a packet would
   --  say so, is not known: all values are taken as they come, and there is no
   --  Take_Failsafe. So a receiver that has lost its transmitter outputs
   --  nothing. If the settings are ever seen in a packet, they have to be left
   --  out here, and Take_Failsafe reads them.
   procedure Take_Channels (P      : Packet;
                            D      : Details;
                            Values : in out Channel_Banks;
                            Fresh  : out Bank_Set);
   function Outputs (D : Details) return Bank is (Lower);

   --  From the end of a packet to that of the next one's preamble there are 6
   --  ms, and that is all the time there is to be on its channel.
   function Grace (D : Details) return Microseconds is (2_000);

   --  ---- Telemetry: there is none ----

   function Wants_Reply (D : Details) return Boolean is (False);
   function Own_Slots (D : Details) return Boolean is (False);
   function Is_Reply_Slot (L : Link) return Boolean is (False);
   function Reply_After (D : Details) return Microseconds is (0);
   function Listen_After (D : Details) return Microseconds is (0);
   function A1_Is_Voltage (D : Details) return Boolean is (False);
   subtype Frame_Index is Positive range 1 .. 1;
   subtype Telemetry_Frame is Byte_Array (Frame_Index);
   procedure Make_Reply (Id     : Transmitter_Id;
                         L      : in out Link;
                         RSSI   : RSSI_dBm;
                         A1, A2 : Analogue_Value;
                         Reply  : out Telemetry_Frame;
                         Last   : out Frame_Index);

   --  ---- Radio ----

   Settings : constant Modem_Settings :=
     (PKTLEN   => 16#FF#,
      PKTCTRL1 => 16#00#,        --  no address, no status bytes
      PKTCTRL0 => 16#02#,        --  receive without end
      FSCTRL1  => 16#0A#, FREQ1   => 16#76#, FREQ0   => 16#27#,
      MDMCFG4  => 16#5C#, MDMCFG3 => 16#3B#,
      MDMCFG2  => 16#01#,        --  15 of the 16 chips of the sync word
      DEVIATN  => 16#47#,
      SYNC1    => 16#6F#, SYNC0   => 16#12#,
      IOCFG0   => 16#00#,        --  GDO0: so many bytes are in the FIFO, 16
      FIFOTHR  => 16#03#);
   function Modem_To_Bind (S : Bind_Signal) return Modem_Settings is
     (Settings);
   function Modem (D : Details) return Modem_Settings is (Settings);

private
   type Chip_Count is range 0 .. Chips_Per_Bit - 1 with Size => 8;
   type Bit_Count is range 0 .. 7 with Size => 8;

   --  Without the head and the signal strength.
   subtype Content_Index is Packet_Index range 2 .. 17;
   type Content is array (Content_Index) of Byte;

   --  The preamble's bits until the packet has to begin. A few more than
   --  there are: the time in which the radio can start is not that exact.
   type Waiting_Time is range 0 .. 56 with Size => 8;

   type Assembly is record
      Row      : Chip_Row   := 0;
      Chips    : Chip_Count := 0;              --  of the bit that has begun
      Window   : Byte       := 0;              --  the last eight bits
      Bits     : Bit_Count  := 0;              --  of the byte that has begun
      Uncertain : Doubt     := 0;
      Waited   : Waiting_Time := 0;
      Has_Begun : Boolean   := False;          --  Next counts
      Next     : Content_Index := Content_Index'First;
      Data     : Content    := (others => 0);
   end record;
end FrSky.LR12;
