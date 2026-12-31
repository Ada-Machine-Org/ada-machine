--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  FrSky.D8 -- the packets of FrSky's D8 (V8/D) radio-control protocol, as
--  a receiver sees them. Pure computation: no radio, no clock, no state, so
--  it is proved and tested on the host. FrSky.Receiver is the state machine
--  that uses it, through FrSky.D8.Protocol.
--
--  Protocol, as published by the open transmitter and receiver projects
--  (sources in spike5_rx_f801/README.md); this is an implementation of its
--  own:
--
--    * The transmitter hops over 47 channels, one slot of 9 ms each. Slots
--      are counted 0 .. 187. In three of four slots it sends the channel
--      values; slot 4 k + 3 belongs to the receiver's telemetry.
--    * Which 47 channels, and the transmitter's identity, the receiver
--      learns once, while binding: ten packets with five entries each, on
--      radio channel 0.
package FrSky.D8
  with Pure, SPARK_Mode
is
   --  A packet as read from the radio: a length byte, the 17 bytes it
   --  announces, and two status bytes that the CC2500 appends. The numbers
   --  are those of the array elements; protocol descriptions count from 0.
   --
   --  In operation:
   --
   --     1    2    3    4    5    6    7         18   19   20
   --  +----+----+----+----+----+----+--- ~~~~~~~ ---+----+----+
   --  | 17 | A  | B  |slot|echo| C  |   channels    |RSSI|CRC |
   --  +----+----+----+----+----+----+--- ~~~~~~~ ---+----+----+
   --                               /                 \
   --     7    8    9   10   11   12   13   14   15   16   17   18
   --  +----+----+----+----+----+----+----+----+----+----+----+----+
   --  | 1L | 2L | 3L | 4L |2H1H|4H3H| 5L | 6L | 7L | 8L |6H5H|8H7H|
   --  +----+----+----+----+----+----+----+----+----+----+----+----+
   --
   --  While binding:
   --
   --     1    2    3    4    5    6    7    8    9   10   11
   --  +----+----+----+----+----+----+----+----+----+----+----+
   --  | 17 |  3 |  1 | A  | B  | N  |h(N)|N+1 |N+2 |N+3 |N+4 | ...
   --  +----+----+----+----+----+----+----+----+----+----+----+
   --
   --           12       17   18   19   20
   --         +--- ~~~~~ ---+----+----+----+
   --     ... |      0      | C  |RSSI|CRC |
   --         +--- ~~~~~ ---+----+----+----+
   --
   --  A, B    the transmitter's identity; C is a third part, not used here
   --  slot    Slot_Counter
   --  echo    Telemetry_Counter, to be sent back with the telemetry
   --  nL, nH  channel n: the lower eight and the upper four bits; of the
   --          two in one byte, the one on the left is in bits 7 .. 4
   --  N       0, 5 .. 45: index of the first of five hop table entries h;
   --          what would lie beyond the table is 0
   --  RSSI    signal strength, as the chip encodes it
   --  CRC     bit 7: the checksum was right; bits 6 .. 0: link quality
   Packet_Length : constant := 20;
   subtype Packet_Index is Positive range 1 .. Packet_Length;
   subtype Packet is Byte_Array (Packet_Index);

   --  Beyond FrSky.Binding there is nothing to learn.
   type Details is null record;
   function Family_Of (D : Details) return Family is (Family_D8);

   function Last_Byte (Length : Byte; D : Details) return Packet_Index is
     (if Length = Packet_Length - 3 then Packet_Length else 1);

   function Is_Intact (P : Packet; D : Details) return Boolean is
     (P (1) = Packet_Length - 3 and then P (20) >= 16#80#);

   function Raw_Signal (P : Packet; D : Details) return Raw_Signal_Strength is
     (P (19));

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

   type Bind_Signal is (D8_Any);       --  one setting of the radio hears all
   function Is_Bind_Packet (P : Packet; S : Bind_Signal) return Boolean is
     (Is_Bind_Start (P (Bind_Start'Range)));
   function Expected (S : Bind_Signal) return Details is (null record);
   --  Bind packets come every 9 ms.
   function Tuning (S : Bind_Signal) return Tuning_Plan is
     ((Step => 4, Time => 25_000));

   function Stored_Details (F : Family) return Details_Count is (0);
   function To_Image (D : Details) return Details_Image is (0, 0);
   procedure To_Details (F     : Family;
                         I     : Details_Image;
                         D     : out Details;
                         Valid : out Boolean);

   procedure Learn (P    : Packet;
                    S    : Bind_Signal;
                    B    : in out Binding;
                    D    : in out Details;
                    Have : in out Fragment_Set)
     with Pre => Is_Bind_Packet (P, S);

   --  ---- In operation ----

   type Slot_Counter is mod 188;
   function Is_Own (P : Packet; Id : Transmitter_Id; D : Details)
     return Boolean is
     (Address (P (2)) = Id.A and then Address (P (3)) = Id.B);
   function Slot (P : Packet) return Slot_Counter is
     (Slot_Counter'Mod (P (4)));
   function Is_Telemetry_Slot (S : Slot_Counter) return Boolean is
     (S mod 4 = 3);

   type Telemetry_Counter is range 0 .. 255 with Size => 8;
   function Echo (P : Packet) return Telemetry_Counter is
     (Telemetry_Counter (P (5)));

   type Link is record
      Counter : Slot_Counter      := 0;        --  the current slot's number
      To_Echo : Telemetry_Counter := 0;
   end record;
   procedure Follow (P : Packet; D : Details; L : in out Link);
   procedure Next_Slot (L : in out Link);
   function Step (L : Link) return Hop_Index is (1);
   function Slot_Time (D : Details) return Microseconds is (9_000);
   function Is_Reply_Slot (L : Link) return Boolean is
     (Is_Telemetry_Slot (L.Counter));

   type Raw_Channels is array (Channel) of Pulse;

   function Raw_Values (P : Packet) return Raw_Channels;

   --  Valid is False if a value lies outside Servo_Pulse; there are no Values
   --  then. A packet is taken whole or not at all.
   procedure Decode (P : Packet; Values : out Channels; Valid : out Boolean)
     with Post => (if not Valid then Values = No_Channels);

   procedure Take_Channels (P      : Packet;
                            D      : Details;
                            Values : in out Channel_Banks;
                            Fresh  : out Bank_Set);
   function Outputs (D : Details) return Bank is (Lower);

   --  ---- Telemetry ----

   subtype Frame_Index is Positive range 1 .. 18;
   subtype Telemetry_Frame is Byte_Array (Frame_Index);

   --  The reply in a telemetry slot. A1 and A2 are the two analogue inputs,
   --  RSSI is the receiver's signal strength, Echo comes from the packet
   --  being answered. The frame's 10 bytes of sensor-hub data stay empty.
   function Telemetry (Id     : Transmitter_Id;
                       A1, A2 : Analogue_Value;
                       RSSI   : RSSI_dBm;
                       Echo   : Telemetry_Counter) return Telemetry_Frame;

   procedure Make_Reply (Id     : Transmitter_Id;
                         L      : in out Link;
                         RSSI   : RSSI_dBm;
                         A1, A2 : Analogue_Value;
                         Reply  : out Telemetry_Frame;
                         Last   : out Frame_Index);

   --  A packet is on air for 7.2 ms of its slot, so 1.8 ms pass between the
   --  end of one and the start of the next. A slot without a packet, and one
   --  with a reply, is over this long after a packet would have ended.
   function Grace (D : Details) return Microseconds is (1_000);
   function Own_Slots (D : Details) return Boolean is (True);
   function A1_Is_Voltage (D : Details) return Boolean is (False);
   function Wants_Reply (D : Details) return Boolean is (True);
   function Reply_After (D : Details) return Microseconds is (1_380);
   function Listen_After (D : Details) return Microseconds is
     (Grace (D));

   --  ---- Radio ----

   Settings : constant Modem_Settings :=
     (PKTLEN   => 16#19#,
      PKTCTRL1 => 16#0D#,        --  drop bad CRC, append status, check ADDR
      PKTCTRL0 => 16#05#,
      FSCTRL1  => 16#08#, FREQ1   => 16#76#, FREQ0   => 16#27#,
      MDMCFG4  => 16#AA#, MDMCFG3 => 16#39#, MDMCFG2 => 16#11#,
      DEVIATN  => 16#42#, others => <>);
   function Modem_To_Bind (S : Bind_Signal) return Modem_Settings is
     (Settings);
   function Modem (D : Details) return Modem_Settings is (Settings);

end FrSky.D8;
