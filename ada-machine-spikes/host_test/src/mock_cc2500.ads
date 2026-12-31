--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Mock_CC2500 -- a CC2500 as its board sees it: levels at SI, SO, SCLK, CSN
--  and GDO0, in simulated time. Written from the datasheet, separately from
--  the driver and from Radio_Checks, with ways to be broken. It holds what
--  the test of the chip uses; packets are Mock_D8_Link's business.
with Machine; use Machine;
with Machine.GPIO;
package Mock_CC2500
  with SPARK_Mode => Off     --  plain test double
is
   type Nanoseconds is range 0 .. 2 ** 62;

   type Line_Fault is (None, Stuck_Low, Stuck_High, Cut);
   type Noise is (Normal, Same_Everywhere, Bottom, Top);

   type Options is record
      SO                : Line_Fault := None;
      GDO0              : Line_Fault := None;
      Part              : Byte := 16#80#;
      Version           : Byte := 16#03#;
      Crystal_Hz        : Nanoseconds := 26_000_000;
      Crystal_Starts    : Boolean := True;
      Crystal_Restarts  : Boolean := True;    --  after SXOFF
      Stuck_Bits        : Byte := 0;          --  of all registers: read as 0
      Bad_Register      : Byte := 16#FF#;     --  has another reset value
      Address_Bit_Lost  : Boolean := False;   --  A0, of registers
      Has_Table_Fault   : Boolean := False;
      Has_FIFO_Fault    : Boolean := False;   --  counts one too few
      Flushes           : Boolean := True;
      Locks             : Boolean := True;
      Locks_Above       : Byte := 0;          --  this channel: not
      Receives          : Boolean := True;
      Strength          : Noise := Normal;
      Flip_Every        : Natural := 0;       --  so many bits: one is wrong
      Tear_Every        : Natural := 0;       --  likewise, readings of a
      --  status register
      Bad_Status_Every  : Natural := 0;       --  so many status bytes: one
      --  is wrong
      Bad_Version_Every : Natural := 0;       --  likewise, readings of it
      Packet_Every      : Natural := 0;       --  so many receptions: one
      --  ends with a packet
   end record;

   procedure Insert (Chip : Options);         --  and power up

   function Time return Nanoseconds;
   type Ticks is mod 2 ** 32;                 --  half a microsecond
   function Now return Ticks;
   procedure Delay_Us (Us : Machine.Microseconds);
   procedure Delay_Ms (Ms : Machine.Milliseconds);

   procedure Set_CS   (To : Machine.GPIO.Level);
   procedure Set_SCK  (To : Machine.GPIO.Level);
   procedure Set_MOSI (To : Machine.GPIO.Level);
   function  SO   return Machine.GPIO.Level;
   function  GDO0 return Machine.GPIO.Level;
   procedure Pull_SO_Up (On : Boolean);
   procedure Discharge_SO;
   procedure Hold_Interrupts;
   procedure Allow_Interrupts;

   --  What nobody may do here: commands that transmit or lead to it, or
   --  writing MCSM1
   function Transmissions return Natural;
   --  And what is wrong use: clocking before the crystal runs, driving SO
   --  against the chip, interrupts held twice, for more than 32 ms or still
   function Offences return Natural;
   function Is_Asleep return Boolean;

end Mock_CC2500;
