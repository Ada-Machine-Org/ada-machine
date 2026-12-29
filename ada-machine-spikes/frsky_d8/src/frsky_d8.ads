--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  FrSky_D8 -- the packets of FrSky's D8 (V8/D) radio-control protocol, as
--  a receiver sees them. Pure computation: no radio, no clock, no state, so
--  it is proved and tested on the host. FrSky_D8.Receiver is the state
--  machine that uses it.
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
with Machine; use Machine;
package FrSky_D8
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
   subtype Packet is Byte_Array (1 .. Packet_Length);

   function Is_Intact (P : Packet) return Boolean is
     (P (1) = Packet_Length - 3 and then P (20) >= 16#80#);

   --  The chip's code for the signal strength: only its driver can read it.
   subtype Raw_Signal_Strength is Byte;
   function Raw_Signal (P : Packet) return Raw_Signal_Strength is (P (19));

   --  The types for single bytes of a packet state their size: left to
   --  itself, the compiler takes two bytes each on AVR.

   --  A is element 2 of every packet: the CC2500 can compare that by itself
   --  and drop what is meant for others.
   type Address is range 0 .. 255 with Size => 8;
   type Transmitter_Id is record
      A, B : Address := 0;
   end record;

   Hop_Count : constant := 47;
   type Hop_Index is mod Hop_Count;
   type Radio_Channel is range 0 .. 255 with Size => 8;
                                               --  the CC2500's CHANNR
   type Hop_Table is array (Hop_Index) of Radio_Channel
     with Component_Size => 8;

   --  Correction for the crystals of both sides, about 1.6 kHz a step: the
   --  value of the CC2500's FSCTRL0.
   type Frequency_Offset is range -128 .. 127;

   --  What binding yields, and all a receiver has to remember.
   type Binding is record
      Id     : Transmitter_Id;
      Offset : Frequency_Offset := 0;
      Hops   : Hop_Table := (others => 0);
   end record;

   --  ---- While binding ----

   Bind_Address : constant Address := 3;
   Bind_Channel : constant Radio_Channel := 0;

   type Fragment_Number is range 0 .. 9;
   function Is_Bind_Packet (P : Packet) return Boolean is
     (Is_Intact (P) and then Address (P (2)) = Bind_Address
      and then P (3) = 1
      and then P (6) <= 45 and then P (6) mod 5 = 0);
   function Bind_Id (P : Packet) return Transmitter_Id is
     ((A => Address (P (4)), B => Address (P (5))));
   function Fragment (P : Packet) return Fragment_Number is
     (Fragment_Number (P (6) / 5))
     with Pre => Is_Bind_Packet (P);

   --  Copy the packet's five entries to their place in Hops.
   procedure Store_Fragment (P : Packet; Hops : in out Hop_Table)
     with Pre => Is_Bind_Packet (P);

   --  ---- In operation ----

   type Slot_Counter is mod 188;
   function Is_From (P : Packet; Id : Transmitter_Id) return Boolean is
     (Is_Intact (P) and then Address (P (2)) = Id.A
      and then Address (P (3)) = Id.B);
   function Slot (P : Packet) return Slot_Counter is
     (Slot_Counter'Mod (P (4)));
   function Is_Telemetry_Slot (S : Slot_Counter) return Boolean is
     (S mod 4 = 3);

   type Telemetry_Counter is range 0 .. 255 with Size => 8;
   function Echo (P : Packet) return Telemetry_Counter is
     (Telemetry_Counter (P (5)));

   --  Channel values are pulse widths in units of 2/3 us.
   type Channel is range 1 .. 8;
   type Pulse is range 0 .. 4_095;
   Shortest : constant Pulse := 1_200;         --  800 us
   Longest  : constant Pulse := 3_300;         --  2200 us
   subtype Servo_Pulse is Pulse range Shortest .. Longest;
   type Raw_Channels is array (Channel) of Pulse;
   type Channels is array (Channel) of Servo_Pulse;
   Centred : constant Channels := (others => 2_250);           --  1500 us

   function Raw_Values (P : Packet) return Raw_Channels;

   --  Valid is False if a value lies outside Servo_Pulse; Values is then
   --  Centred and must not be used. A packet is taken whole or not at all.
   procedure Decode (P : Packet; Values : out Channels; Valid : out Boolean)
     with Post => (if not Valid then Values = Centred);

   --  ---- Telemetry ----

   subtype Telemetry_Frame is Byte_Array (1 .. 18);

   type RSSI_dBm is range -128 .. 127 with Size => 8;
   type Analogue_Value is range 0 .. 255 with Size => 8;

   --  The reply in a telemetry slot. A1 and A2 are the two analogue inputs,
   --  RSSI is the receiver's signal strength, Echo comes from the packet
   --  being answered. The frame's 10 bytes of sensor-hub data stay empty.
   function Telemetry (Id     : Transmitter_Id;
                       A1, A2 : Analogue_Value;
                       RSSI   : RSSI_dBm;
                       Echo   : Telemetry_Counter) return Telemetry_Frame;

end FrSky_D8;
