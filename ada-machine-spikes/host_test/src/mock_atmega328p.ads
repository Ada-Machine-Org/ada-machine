--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Mock_ATmega328P -- the serial programming interface of an ATmega328P, down
--  to the edges of SCK, MOSI, MISO and RESET, for the checks of AVR_ISP.
--  Time passes only in Delay_Us and Delay_Ms, and 1 us per look at the clock.
--
--  Commands and times are written down here a second time, from the data
--  sheet and not from the driver. What it does not say is decided against
--  the programmer: an edge that comes too soon is lost, an instruction during
--  a write is ignored, and after an erase the lock bits hold until the next
--  start.
with Machine; use Machine;
with Machine.GPIO;

package Mock_ATmega328P
  with SPARK_Mode => Off
is
   type Signature_Bytes is array (0 .. 2) of Byte;

   type Setting is record
      Is_There      : Boolean := True;      --  if not, MISO is high
      Signature     : Signature_Bytes := (16#1E#, 16#95#, 16#0F#);
      Low_Fuse      : Byte := 16#FF#;
      High_Fuse     : Byte := 16#D9#;
      Extended_Fuse : Byte := 16#FF#;
      Lock_Bits     : Byte := 16#FF#;
      CPU_Hz        : Hertz := 16_000_000;
      Is_Echoing    : Boolean := True;      --  also after the first one
      Rise_Us       : Microseconds := 2;    --  of RESET
      Reset_Shorted : Boolean := False;
      Is_MISO_Tied  : Boolean := False;     --  to MOSI, and no chip
      Idle_MISO     : Machine.GPIO.Level := Machine.GPIO.High;
      --  when nobody drives it
      Deaf_Starts   : Natural := 0;         --  pulses on RESET without effect
      Stays_Busy    : Boolean := False;     --  after an erase or a write
      Stays_Locked  : Boolean := False;
      Bad_Cell      : Integer := -1;        --  in the flash: loses a bit
      Lost_After    : Natural := 0;         --  instructions; 0: never
      Slips_After   : Natural := 0;         --  then the chip sees an edge
      --  of SCK more than there was
   end record;

   --  Another chip. Its memory is that of a used one.
   procedure Insert (Chip : Setting := (others => <>));

   --  Whatever a programmer must not do. Counted from Insert on.
   type Offence is
     (Wrote_Fuse_Or_Lock, Wrote_EEPROM, Unknown_Instruction,
      Edge_Too_Soon,          --  SCK faster than the processor allows
      Enabled_Too_Soon,       --  less than 20 ms after RESET
      Disturbed_While_Busy,   --  other than by a poll
      Page_Not_Erased,        --  before a write
      Lines_Fighting);        --  against the outputs of a running program
   function Count (Kind : Offence) return Natural;
   --  All but Edge_Too_Soon, which belongs to looking for a clock
   function Offences return Natural;

   function Erasures return Natural;
   function Page_Writes return Natural;
   function Instructions_Seen return Natural;
   function Are_Lines_Free return Boolean; --  RESET too
   function Flash (Address : Natural) return Byte;     --  in bytes
   function EEPROM (Address : Natural) return Byte;
   procedure Set_Flash (Address : Natural; Value : Byte);
   function Lock_Bits return Byte;

   --  The programmer's side
   procedure Set_SCK (To : Machine.GPIO.Level);
   procedure Set_MOSI (To : Machine.GPIO.Level);
   function  Get_MISO return Machine.GPIO.Level;
   procedure Set_Reset (To : Machine.GPIO.Level);     --  High: let go
   function  Get_Reset return Machine.GPIO.Level;
   procedure Take_Lines;
   procedure Release_Lines;

   procedure Delay_Us (Us : Microseconds);
   procedure Delay_Ms (Ms : Milliseconds);
   type Ticks is mod 2**32;
   Ticks_Per_Second : constant := 1_000_000;
   function Now return Ticks;
end Mock_ATmega328P;
