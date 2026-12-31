--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Mock_LR12_Link -- as Mock_D16_Link, for LR12: a CC2500 behind an SPI bus,
--  an LR12 transmitter, and the time in which both live. Time passes only
--  when the driver does something: reading the clock, moving a byte or
--  waiting.
--
--  The transmitter is written from the protocol description separately from
--  FrSky.LR12: it shares no code with what it tests. Here the chip is
--  simulated chip by chip (those of the code): it looks for its sync word in
--  what is on its channel, and that is noise if nobody sends. So it finds one
--  in the noise now and then, and the FIFO overflows if nobody reads it.
with Machine; use Machine;
with Machine.GPIO;
with Machine.SPI;
package Mock_LR12_Link
  with SPARK_Mode => Off     --  plain test double
is

   type Microseconds is range 0 .. 2 ** 60;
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

   --  The chip
   procedure Power_Up;
   function Uncalibrated return Natural;   --  sync words found so
   function Overflows    return Natural;
   --  Of an empty FIFO, or of its last byte while the chip receives
   function Misreadings  return Natural;
   function Transmissions return Natural;  --  commands to send, bytes for it

   --  The transmitter
   type Mode is (Off, Binding, Sending);
   type Values is array (1 .. 12) of Natural;            --  0 .. 2047, raw
   procedure Transmit (What : Mode);
   procedure Set_Id (A, B : Byte);
   procedure Set_Receiver_Number (To : Byte);
   procedure Set_Twelve (On : Boolean);                  --  or six channels
   --  Each place alternates between its two channels, but a lower value that
   --  has changed goes first, as an X-Lite was seen to do it.
   procedure Set_Values (V : Values);
   --  From now on the lower value in this place changes with every packet, by
   --  one up and down.
   subtype Place is Positive range 1 .. 6;
   procedure Move_Stick (C : Place; On : Boolean);
   procedure Set_Audible_Offsets (From, To : Integer);
   function Hop (I : Natural) return Byte;               --  0 .. 46

   procedure Lose (Packets : Natural);                   --  the next ones
   --  In each of the next ones, chips 1290 to 1507 come one too late: so were
   --  23 of 2,743 on the board.
   procedure Displace (Packets : Natural);
   subtype Per_Mille is Natural range 0 .. 1_000;
   procedure Set_Wrong_Chips (To : Per_Mille);

   function Sent return Natural;                         --  data packets

   --  For tests without a radio: the packet that comes next, chip by chip;
   --  the first of them is in bit 7 of the first byte.
   subtype On_Air is Byte_Array (1 .. 256);
   function Next_Packet return On_Air;
   function Random return Byte;
end Mock_LR12_Link;
