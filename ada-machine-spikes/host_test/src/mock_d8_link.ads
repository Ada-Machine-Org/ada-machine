--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Mock_D8_Link -- the world around FrSky_D8.Receiver on the host: a CC2500
--  behind an SPI bus, a D8 transmitter, and the time in which both live.
--  Time passes only when the driver does something: reading the clock,
--  moving a byte (as long as on the ATmega328P's software SPI) or waiting.
--
--  The transmitter is written from the protocol description separately from
--  FrSky_D8: it shares no code with what it tests.
with Machine; use Machine;
with Machine.GPIO;
with Machine.SPI;
package Mock_D8_Link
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

   --  The chip
   procedure Power_Up (Part_Number : Byte := 16#80#);
   function Uncalibrated_Hops return Natural;
                          --  receptions or replies on a channel whose own
                          --  calibration values were not in place

   --  The transmitter
   type Mode is (Off, Binding, Sending);
   type Widths is array (1 .. 8) of Natural;             --  raw, 2/3 us
   procedure Transmit (What : Mode);
   procedure Set_Id (A, B : Byte);
   procedure Set_Widths (W : Widths);
   procedure Set_Audible_Offsets (From, To : Integer);
                          --  FSCTRL0 values at which the chip hears it
   procedure Lose (Packets : Natural);                 --  the next ones
   function Hop (I : Natural) return Byte;             --  0 .. 46

   function Sent      return Natural;                  --  data packets
   function Delivered return Natural;                  --  ... received
   --  Telemetry replies: heard by the transmitter, or sent at a time or on a
   --  channel where it does not listen.
   function Replies_Heard  return Natural;
   function Replies_Missed return Natural;
   function Last_Reply     return Byte_Array;          --  1 .. 18
   function Last_Echo      return Byte;

end Mock_D8_Link;
