--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  FrSky -- what FrSky's radio-control protocols for the CC2500 have in
--  common, seen from a receiver:
--
--    * The transmitter hops over 47 channels, one slot each.
--    * Which channels, and the transmitter's identity, the receiver learns
--      once, while binding, on radio channel 0.
--    * The receiver answers with telemetry, among it its signal strength;
--      but not in LR12.
--
--  FrSky.Generic_Protocol is the signature of what differs; FrSky.D8,
--  FrSky.D16 and FrSky.LR12 conform to it, and FrSky.Auto, which is all of
--  them and finds out while binding. FrSky.Receiver is the state machine for all of them.
with Machine; use Machine;
package FrSky
  with Pure, SPARK_Mode
is
   --  The types for single bytes of a packet state their size: left to
   --  itself, the compiler takes two bytes each on AVR.

   --  The transmitter's identity. A is the first byte after the length in
   --  every packet: the CC2500 can compare that by itself and drop what is
   --  meant for others.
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

   --  What binding yields in every protocol. A protocol can add details.
   type Binding is record
      Id     : Transmitter_Id;
      Offset : Frequency_Offset := 0;
      Hops   : Hop_Table := (others => 0);
   end record;

   --  ---- While binding ----

   Bind_Address : constant Address := 3;
   Bind_Channel : constant Radio_Channel := 0;

   --  Ten fragments with five entries of the hop table each.
   type Fragment_Number is range 0 .. 9;
   type Fragment_Set is array (Fragment_Number) of Boolean;

   --  The start of a packet that carries one; the numbers are those of the
   --  array elements, protocol descriptions count from 0:
   --
   --     1    2    3    4    5    6    7    8    9   10   11
   --  +----+----+----+----+----+----+----+----+----+----+----+
   --  |len |  3 |  1 | A  | B  | N  |h(N)|N+1 |N+2 |N+3 |N+4 | ...
   --  +----+----+----+----+----+----+----+----+----+----+----+
   --
   --  A, B    the transmitter's identity
   --  N       0, 5 .. 45: index of the first of five hop table entries h;
   --          what would lie beyond the table is 0
   subtype Bind_Start is Byte_Array (1 .. 11);

   function Is_Bind_Start (S : Bind_Start) return Boolean is
     (Address (S (2)) = Bind_Address and then S (3) = 1
      and then S (6) <= 45 and then S (6) mod 5 = 0);
   function Bind_Id (S : Bind_Start) return Transmitter_Id is
     ((A => Address (S (4)), B => Address (S (5))));
   function Fragment (S : Bind_Start) return Fragment_Number is
     (Fragment_Number (S (6) / 5))
     with Pre => Is_Bind_Start (S);
   --  Copy the packet's five entries to their place in Hops.
   procedure Store_Fragment (S : Bind_Start; Hops : in out Hop_Table)
     with Pre => Is_Bind_Start (S);

   --  ---- Output ----

   --  Channel values come in banks of eight, 1 to 8 and 9 to 16. A Channel is
   --  one of a bank; this receiver has servo outputs for one of the two.
   type Channel is range 1 .. 8;
   type Bank is (Lower, Upper);
   type Bank_Set is array (Bank) of Boolean;

   --  The values are pulse widths in units of 2/3 us.
   type Pulse is range 0 .. 4_095;
   Shortest : constant Pulse := 1_200;         --  800 us
   Longest  : constant Pulse := 3_300;         --  2200 us
   subtype Servo_Pulse is Pulse range Shortest .. Longest;

   --  A channel that the transmitter does not send, or has not sent yet, has
   --  no value. That is not a short pulse, but none.
   No_Value : constant Pulse := 0;
   subtype Channel_Value is Pulse
     with Static_Predicate => Channel_Value in No_Value | Servo_Pulse;
   type Channels is array (Channel) of Channel_Value;
   No_Channels : constant Channels := (others => No_Value);
   type Channel_Banks is array (Bank) of Channels;

   --  What a serial output for all channels, such as S-Bus, has to tell.
   type Reception is record
      Values      : Channel_Banks;       --  the last ones
      Sixteen     : Boolean;             --  channels above 8 have come within
                                         --  the last second
      Frame_Lost  : Boolean;             --  the last slot's packet
      In_Failsafe : Boolean;             --  no values for a second, or never:
                                         --  Values are not the sticks', but
                                         --  what the failsafe asks for
   end record;

   --  ---- Telemetry ----

   type RSSI_dBm is range -128 .. 127 with Size => 8;

   --  Signal strength as transmitters display it: 44 is -88 dBm.
   type Displayed_RSSI is range 1 .. 127;
   function To_Display (S : RSSI_dBm) return Displayed_RSSI is
     (Displayed_RSSI
        (Integer'Max (1, Integer'Min (127, Integer (S) * 9 / 8 + 143))));

   type Analogue_Value is range 0 .. 255 with Size => 8;

   --  The chip's code for the signal strength: only its driver can read it.
   subtype Raw_Signal_Strength is Byte;

   --  ---- Storage ----

   --  Which protocol a binding is for: its first byte when stored.
   type Family is (Family_LR12, Family_D16, Family_D8) with Size => 8;
   for Family use
     (Family_LR12 => 16#12#, Family_D16 => 16#16#, Family_D8 => 16#D8#);
   function To_Tag (F : Family) return Byte is (Family'Enum_Rep (F));
   function Is_Tag (B : Byte) return Boolean is
     (for some F in Family => To_Tag (F) = B);
   function To_Family (Tag : Byte) return Family is
     (if Tag = To_Tag (Family_D8) then Family_D8
      elsif Tag = To_Tag (Family_LR12) then Family_LR12
      else Family_D16)
     with Pre => Is_Tag (Tag), Post => To_Tag (To_Family'Result) = Tag;

   --  A protocol can keep up to two bytes beyond Binding in a stored one.
   subtype Details_Image is Byte_Array (1 .. 2);
   type Details_Count is range 0 .. 2;

   --  ---- Radio ----

   --  Registers of the CC2500, by their names in its data sheet, that
   --  differ from protocol to protocol. The rest is in FrSky.Receiver.
   type Register_Value is new Byte;
   type Modem_Settings is record
      PKTLEN, PKTCTRL1, PKTCTRL0                      : Register_Value;
      FSCTRL1, FREQ1, FREQ0                           : Register_Value;
      MDMCFG4, MDMCFG3, MDMCFG2, DEVIATN              : Register_Value;
      --  As D8 and D16 have them: the chip's own sync word, and GDO0 is high
      --  while a whole packet is in the FIFO.
      SYNC1   : Register_Value := 16#D3#;
      SYNC0   : Register_Value := 16#91#;
      IOCFG0  : Register_Value := 16#01#;
      FIFOTHR : Register_Value := 16#0E#;
   end record;

   --  How to find the frequency offset while binding: listen for this time at
   --  every so many offsets.
   type Offset_Step is range 1 .. 64;
   type Tuning_Plan is record
      Step : Offset_Step;
      Time : Microseconds;
   end record;

   --  ---- Packets in pieces ----

   --  A packet that does not fit into the chip's FIFO, or whose coding the
   --  chip does not know, is read while it arrives. GDO0 then has to be high
   --  while there is more than a Piece in the FIFO: the last byte in it must
   --  not be read as long as the chip receives.
   subtype Piece is Byte_Array (1 .. 8);
   type Progress is
     (Incomplete,
      Begun,               --  its beginning was in this piece: now is the
                           --  time to measure the signal strength
      Complete,
      Hopeless);           --  no packet, or one too damaged to go on

end FrSky;
