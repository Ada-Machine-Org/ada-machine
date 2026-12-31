--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  FrSky.D16 -- the packets of FrSky's ACCST D16 radio-control protocol
--  (called D16 or X in transmitter menus), as a receiver sees them. Pure
--  computation: no radio, no clock, no state, so it is proved and tested on
--  the host. FrSky.Receiver is the state machine that uses it, through
--  FrSky.D16.Protocol.
--
--  Protocol, as published by the open transmitter and receiver projects
--  (sources in spike5_rx_f801/README.md); this is an implementation of its
--  own:
--
--    * The transmitter sends in every slot. It does not hop to the next
--      entry of the table but some entries further; each packet says how far.
--    * The receiver answers in the same slot, on the same channel.
--    * There are four variants. A transmitter sold in the EU listens before
--      it talks (LBT), one for the rest of the world (FCC) does not; the
--      radio settings differ. In 2020 FrSky's version 2 replaced version 1.
--      Neither understands the other: another way to bind, a hop table that
--      follows from the identity, and the chip's checksum added to the
--      protocol's own. Binding finds out the variant.
with FrSky.Failsafe;
with System;
package FrSky.D16
  with Pure, SPARK_Mode
is
   type Region  is (LBT, FCC);
   type Version is (V1, V2);

   --  A packet as read from the radio: a length byte, the 32 (LBT, version
   --  1) or 29 bytes (all others) it announces, and two status bytes that
   --  the CC2500 appends. The numbers are those of the array elements;
   --  protocol descriptions count from 0.
   --
   --  In operation:
   --
   --     1    2    3    4    5    6    7    8    9   10        21   22
   --  +----+----+----+----+----+----+----+----+----+--- ~~~~~ ---+----+
   --  |len | A  | B  | C  |step/hop | No |flag| 0  |  channels   |seq | ...
   --  +----+----+----+----+----+----+----+----+----+--- ~~~~~ ---+----+
   --                                              /               \
   --    10   11   12   13   14   15   16   17   18   19   20   21
   --  +----+----+----+----+----+----+----+----+----+----+----+----+
   --  | 1L |2L1H| 2H | 3L |4L3H| 4H | 5L |6L5H| 6H | 7L |8L7H| 8H |
   --  +----+----+----+----+----+----+----+----+----+----+----+----+
   --
   --           23         len-1  len len+1 len+2 len+3
   --         +--- ~~~~~~~ ---+----+----+----+----+
   --     ... |  S.Port data  |checksum |RSSI| .. |
   --         +--- ~~~~~~~ ---+----+----+----+----+
   --
   --  While binding, version 1 (the first part is FrSky.Bind_Start):
   --
   --     1         4    5    6    7        11   12   13   14        17
   --  +--- ~~~ ---+----+----+----+--- ~~~ ---+----+----+--- ~~~~~ ---+
   --  |len, 3, 1  | A  | B  | N  |5 hops     | C  | No |telemetry off| ...
   --  +--- ~~~ ---+----+----+----+--- ~~~ ---+----+----+--- ~~~~~ ---+
   --
   --          18        21   22        len-1  len len+1 len+2 len+3
   --         +--- ~~~~~ ---+--- ~~~~~~~ ---+----+----+----+----+
   --     ... | upper bank  |       0       |checksum |RSSI| .. |
   --         +--- ~~~~~ ---+--- ~~~~~~~ ---+----+----+----+----+
   --
   --  While binding, version 2; from 4 to len-1 masked with 16#A7#:
   --
   --     1         4    5    6    7    8    9     len-1  len
   --  +--- ~~~ ---+----+----+----+----+----+--- ~~~ ---+----+- ~~~
   --  |len, 3, 1  | A  | B  | C  | No |flag|  unknown  |checksum ...
   --  +--- ~~~ ---+----+----+----+----+----+--- ~~~ ---+----+- ~~~
   --
   --  A, B      the transmitter's identity
   --  C         a third part of it; goes back with the telemetry
   --  step/hop  in 5, bits 5 .. 0: index of this packet's hop table entry;
   --            6 and bits 7, 6 of 5: how many entries further the next is
   --  No        the receiver number that is set in the transmitter's model
   --  flag      in operation, bit 4: one of the values is a setting for the
   --            failsafe, and bits 3 .. 1 say which (Take_Failsafe); bit 5:
   --            range check;
   --            in version 2's binding, bit 6: telemetry off; bit 7: upper
   --            bank
   --  nL, nH    channel n: the lower and the upper bits of its 12; of the
   --            two in one byte, the one on the left is in bits 7 .. 4
   --  seq       Sequence, for the S.Port data in both directions
   --  telemetry off, upper bank: 16#55AA_5AA5# if so
   --  checksum  of 4 .. len-1, high byte first
   --  RSSI      signal strength, as the chip encodes it
   subtype Packet_Index is Positive range 1 .. 35;
   subtype Packet is Byte_Array (Packet_Index);

   type Receiver_Number is range 0 .. 255 with Size => 8;

   --  What binding tells beyond FrSky.Binding. Whether the transmitter sends
   --  8 or 16 channels is not among it; the packets in operation show that.
   type Details is record
      Made_For  : Region          := LBT;
      Speaks    : Version         := V1;
      Number    : Receiver_Number := 0;
      Outputs   : Bank            := Lower;
      Telemetry : Boolean         := True;
   end record;
   function Family_Of (D : Details) return Family is (Family_D16);

   Long_Packet  : constant Byte := 32;
   Short_Packet : constant Byte := 29;
   function Last_Byte (Length : Byte; D : Details) return Packet_Index is
     (if Length = Long_Packet then 35
      elsif Length = Short_Packet then 32
      else 1);

   --  A CRC of 16 bits: its table is that of the reflected CCITT polynomial
   --  (16#8408#), but it is shifted the other way, high byte first.
   type Checksum is mod 2 ** 16;
   function Checksum_Of (Data : Byte_Array; From : Checksum := 0)
     return Checksum;

   function Is_Intact (P : Packet; D : Details) return Boolean;
   function Raw_Signal (P : Packet; D : Details) return Raw_Signal_Strength is
     (if P (1) = Long_Packet then P (34) else P (31));

   --  A whole packet fits into the chip's FIFO.
   function In_Pieces (D : Details) return Boolean is (False);
   type Assembly is null record;
   procedure Start_Packet (A : in out Assembly) is null;
   procedure Take_Piece (A    : in out Assembly;
                         Data : Piece;
                         How  : out Progress);
   function To_Packet (A : Assembly; Signal : Raw_Signal_Strength)
     return Packet is (others => 0);

   --  ---- While binding ----

   --  As stored: a Stored_Variant, and the receiver number.
   type Unused_Bits is mod 2 ** 4;
   type Stored_Variant is record
      Made_For  : Region;
      Speaks    : Version;
      Outputs   : Bank;
      Telemetry : Boolean;
      Unused    : Unused_Bits;                 --  0
   end record
     with Size => 8, Bit_Order => System.Low_Order_First;
   for Stored_Variant use record
      Made_For  at 0 range 0 .. 0;
      Speaks    at 0 range 1 .. 1;
      Outputs   at 0 range 2 .. 2;
      Telemetry at 0 range 3 .. 3;
      Unused    at 0 range 4 .. 7;
   end record;
   function Stored_Details (F : Family) return Details_Count is (2);
   function To_Image (D : Details) return Details_Image;
   procedure To_Details (F     : Family;
                         I     : Details_Image;
                         D     : out Details;
                         Valid : out Boolean);

   --  The two LBT variants share the radio's settings, and their packets
   --  differ in length. The FCC ones differ in data rate.
   type Bind_Signal is (LBT, FCC_V1, FCC_V2);
   function Is_Bind_Packet (P : Packet; S : Bind_Signal) return Boolean;
   function Expected (S : Bind_Signal) return Details is
     (Made_For => (case S is when LBT => LBT, when FCC_V1 | FCC_V2 => FCC),
      Speaks   => (case S is when LBT | FCC_V1 => V1, when FCC_V2 => V2),
      others   => <>);
   --  Bind packets come every 9 ms.
   function Tuning (S : Bind_Signal) return Tuning_Plan is
     ((Step => 4, Time => 25_000));
   procedure Learn (P    : Packet;
                    S    : Bind_Signal;
                    B    : in out Binding;
                    D    : in out Details;
                    Have : in out Fragment_Set)
     with Pre => Is_Bind_Packet (P, S);

   --  Version 2 does not send the hop table; it follows from the identity.
   function Hops_Of (Id : Transmitter_Id; R : Region) return Hop_Table;

   --  ---- In operation ----

   --  The receiver number has to match: a transmitter whose other model is
   --  selected does not move this one's servos.
   function Is_Own (P : Packet; Id : Transmitter_Id; D : Details)
     return Boolean is
     (Address (P (2)) = Id.A and then Address (P (3)) = Id.B
      and then Receiver_Number (P (7)) = D.Number);

   --  Both sides number their packets with S.Port data. This is what a
   --  packet says about it.
   type Data_Number is mod 4;
   type Sequence is record
      Number    : Data_Number := 0;            --  the sender's own
      Unused    : Boolean     := False;
      Restart   : Boolean     := False;        --  asks for a new start
      Expected  : Data_Number := 0;            --  next from the other side
      Repeat    : Boolean     := False;        --  send that one again
      Restarted : Boolean     := False;        --  confirms a new start
   end record
     with Size => 8, Bit_Order => System.Low_Order_First;
   for Sequence use record
      Number    at 0 range 0 .. 1;
      Unused    at 0 range 2 .. 2;
      Restart   at 0 range 3 .. 3;
      Expected  at 0 range 4 .. 5;
      Repeat    at 0 range 6 .. 6;
      Restarted at 0 range 7 .. 7;
   end record;
   function To_Sequence (B : Byte) return Sequence;
   function To_Byte (S : Sequence) return Byte;

   type Link is record
      Step      : Hop_Index := 1;
      Id_C      : Byte      := 0;
      Received  : Sequence;
      Send_RSSI : Boolean   := True;           --  or else the voltage
   end record;
   procedure Follow (P : Packet; D : Details; L : in out Link);
   procedure Next_Slot (L : in out Link) is null;
   function Step (L : Link) return Hop_Index is (L.Step);
   function Slot_Time (D : Details) return Microseconds is (9_000);

   --  Values are pulse widths in units of 2/3 us; 1024 is 1500 us. The place
   --  that has a setting for the failsafe is left out: see Take_Failsafe.
   --
   --  Each of the eight places says by itself which bank its value is of, and
   --  a packet can have both. Seen from an X-Lite (LBT, version 1): a place
   --  alternates between the banks, but a lower value that has changed goes
   --  first. While a stick moves, the upper channel in its place has to wait:
   --  up to 0.25 s were seen. The open transmitters send whole packets of each
   --  bank in turn, and for 9 to 15 channels a mixture.
   --
   --  0 means that there is no such channel. The X-Lite sends it in all upper
   --  places when it is set to 8 channels. It is not a very short pulse: the
   --  open transmitters limit a value to 1 .. 2046, and 0 has a meaning of its
   --  own in failsafe packets too ("no pulses"). None of them sends 0 in the
   --  lower bank of another packet; it is taken in the same way there.
   procedure Take_Channels (P      : Packet;
                            D      : Details;
                            Values : in out Channel_Banks;
                            Fresh  : out Bank_Set);

   --  The setting for the failsafe that a packet carries, if any.
   --
   --  Every 9.7 s, 8 or 16 packets in a row have bit 4 set in the flag, one
   --  for each channel that is sent. Bits 3 .. 1 count them, twice over if
   --  there are 16: they tell the place, 1 to 8, that has the setting instead
   --  of a value for now. Which bank it is for is said as ever; the lower one
   --  comes first. 0 means no pulses, 2047 to hold the last value, and all
   --  others are values. The other seven places have values for now.
   --
   --  Seen from an X-Lite (LBT, version 1, 16 channels), and so in the open
   --  transmitters, with 9.3 s. As values, only 1024 has been seen.
   procedure Take_Failsafe (P     : Packet;
                            D     : Details;
                            Found : in out Failsafe.Collections;
                            Fresh : in out Bank_Set);

   function Outputs (D : Details) return Bank is (D.Outputs);

   --  ---- Telemetry ----

   --     1    2    3    4    5    6    7    8        13   14   15
   --  +----+----+----+----+----+----+----+--- ~~~ ---+----+----+
   --  | 14 | A  | B  | C  |val |seq | 0  |     0     |checksum |
   --  +----+----+----+----+----+----+----+--- ~~~ ---+----+----+
   --
   --  val  in turn the signal strength, with bit 7 set, and A1 in 0.1 V
   --  7    the number of bytes of S.Port data that follow: none
   subtype Frame_Index is Positive range 1 .. 15;
   subtype Telemetry_Frame is Byte_Array (Frame_Index);

   --  Everything the transmitter sends is acknowledged, and nothing is ever
   --  sent, so there is no state to keep and nothing to repeat.
   function Answer (To : Sequence) return Sequence is
     (if To.Restart then (Restart | Restarted => True, others => <>)
      else (Number => To.Expected, Expected => To.Number + 1, others => <>));

   procedure Make_Reply (Id     : Transmitter_Id;
                         L      : in out Link;
                         RSSI   : RSSI_dBm;
                         A1, A2 : Analogue_Value;
                         Reply  : out Telemetry_Frame;
                         Last   : out Frame_Index);

   function Is_Reply_Slot (L : Link) return Boolean is (False);
   function Wants_Reply (D : Details) return Boolean is (D.Telemetry);

   --  From the end of a packet. The packet is on air for 3.3 ms (LBT) or
   --  4.3 ms (FCC), the reply for 2.1 or 2.7 ms at most, and the next packet
   --  begins 9 ms after this one. The transmitter needs 0.7 ms (LBT) or 0.9
   --  ms (FCC) before it listens, and stops 4.8 or 4.1 ms after the end.
   --  Listening again ends a reply that is still on air.
   --
   --  These are the times of an open transmitter. Measured with an X-Lite
   --  (LBT): of the replies due after 1_450 us, a quarter was not confirmed;
   --  of those due after 1_600, 1_750 and 1_900 us, 2 in 1_000. So LBT takes
   --  the middle of what worked. Betaflight's 1.4 ms count from when it has
   --  read the packet.
   function Reply_After (D : Details) return Microseconds is
     (case D.Made_For is when LBT => 1_750, when FCC => 900);
   function Listen_After (D : Details) return Microseconds is
     (case D.Made_For is when LBT => 4_050, when FCC => 4_250);
   function Grace (D : Details) return Microseconds is (3_000);
   function Own_Slots (D : Details) return Boolean is (False);
   function A1_Is_Voltage (D : Details) return Boolean is (True);

   --  ---- Radio ----

   function Modem_To_Bind (S : Bind_Signal) return Modem_Settings;
   function Modem (D : Details) return Modem_Settings;

end FrSky.D16;
