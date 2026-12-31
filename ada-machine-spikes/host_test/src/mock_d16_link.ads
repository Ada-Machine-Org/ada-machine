--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Mock_D16_Link -- as Mock_D8_Link, for D16: a CC2500 behind an SPI bus, a
--  D16 transmitter of any of the four variants, and the time in which both
--  live. Time passes only when the driver does something: reading the clock,
--  moving a byte or waiting.
--
--  The transmitter is written from the protocol description separately from
--  FrSky.D16: it shares no code with what it tests, not even the checksum.
--  Its times are those of the open transmitter (DIY-Multiprotocol-TX-Module):
--  when it sends, when it has switched to listening, when it stops.
with Machine; use Machine;
with Machine.GPIO;
with Machine.SPI;
package Mock_D16_Link
  with SPARK_Mode => Off     --  plain test double
is

   type Microseconds is range 0 .. 2 ** 62;
   type Ticks is mod 2 ** 32;                          --  1 us each
   function Now return Ticks;
   function Time return Microseconds;

   --  The bus
   procedure Exchange (TX : Byte_Array; RX : out Byte_Array;
                       Timeout_Ms : Machine.Milliseconds;
                       Status : in out Machine.SPI.Transaction_Status);
   procedure Set_CS (To : Machine.GPIO.Level);
   function  GDO0 return Machine.GPIO.Level;
   procedure Delay_Us (Us : Machine.Microseconds);
   procedure Delay_Ms (Ms : Machine.Milliseconds);
   procedure Set_Byte_Time (Us : Microseconds);       --  at first 25

   --  The chip
   procedure Power_Up;
   procedure Set_Dead (Dead : Boolean);   --  answers nothing but zeros
   function Uncalibrated_Hops return Natural;
   function Underflows return Natural;    --  bytes read from an empty FIFO

   --  The transmitter
   type Variant is (LBT_1, LBT_2, FCC_1, FCC_2);
   type Mode is (Off, Binding, Sending);
   type Values is array (1 .. 16) of Natural;         --  1 .. 2046, raw
   procedure Set_Variant (V : Variant);
   procedure Transmit (What : Mode);
   procedure Set_Id (A, B : Byte);
   procedure Set_Receiver_Number (To : Byte);
   procedure Set_Bind_Flags (Telemetry_Off, Upper_Bank : Boolean);
   procedure Set_Sixteen (On : Boolean);              --  or eight channels
   --  Between the two, 9 to 15.
   subtype Upper_Count is Natural range 0 .. 8;
   procedure Set_Upper (Count : Upper_Count);
   --  By_Packet, as the open transmitters do it: every second packet has the
   --  upper values there are, in its first places, and lower ones in the rest.
   --  By_Place, as an X-Lite was seen to do it: each place alternates between
   --  the banks by itself, but a lower value that has changed goes first; and
   --  an upper channel that there is not is sent as 0.
   type Scheme is (By_Packet, By_Place);
   procedure Set_Scheme (To : Scheme);                --  after Set_Values
   --  From now on the lower value in this place changes with every packet, by
   --  one up and down.
   subtype Place is Positive range 1 .. 8;
   procedure Move_Stick (C : Place; On : Boolean);
   procedure Set_Values (V : Values);
   --  Settings for the failsafe: raw, 0 for no pulses, 2047 to hold the last
   --  value. One for each channel that is sent, in as many packets in a row,
   --  once after so many packets; the first time after half of them.
   Failsafe_Period : constant := 1_075;               --  9.7 s
   procedure Set_Failsafe (V : Values);
   procedure Stop_Failsafe;                           --  "not set"
   function Failsafe_Sent return Natural;             --  the next one to send,
                                                      --  1 .. 16, or 0
   procedure Set_Audible_Offsets (From, To : Integer);
   procedure Lose (Packets : Natural);                --  the next ones
   procedure Spoil (Packets : Natural);               --  a bit of each
   procedure Deafen (Replies : Natural);              --  to the next ones
   function Hop (I : Natural) return Byte;            --  0 .. 46

   function Sent      return Natural;                 --  data packets
   function Delivered return Natural;                 --  ... received

   --  Telemetry replies: Heard if they came when and where the transmitter
   --  listens, and with a right checksum and identity.
   function Replies_Heard  return Natural;
   function Replies_Missed return Natural;
   function Last_Reply     return Byte_Array;         --  1 .. 15
   --  Its book-keeping of the sequence numbers: replies with another number
   --  than expected, and requests to send something again.
   function Out_Of_Sequence return Natural;
   function Asked_Again     return Natural;
   function Last_RSSI       return Natural;           --  0 .. 127
   function Last_Voltage    return Natural;
end Mock_D16_Link;
