--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Radio_Report -- what the test of the radio chip has found, as typed values
--  and as the bytes that go into the EEPROM. tools/radio_report.py reads them;
--  the order of the bytes is that of Encode, and changes with Format.
with Machine; use Machine;
package Radio_Report
  with SPARK_Mode
is
   --  In this order; a failure is shown by as many flashes as its number,
   --  from 1.
   type Check is
     (Answers,           --  SPI, identity
      Memory,            --  registers, PATABLE, fill level of the FIFO
      GDO0_Line,         --  the chip can drive its output both ways
      Crystal,           --  starts, and has the right frequency
      Synthesizer,       --  calibrates and locks over the whole band
      Receiver);         --  signal strengths that a receiver can have
   type Outcome is (Not_Run, Passed, Failed);
   type Outcomes is array (Check) of Outcome;

   function All_Passed (Results : Outcomes) return Boolean is
     (for all R of Results => R = Passed);
   function Has_Failure (Results : Outcomes) return Boolean is
     (for some R of Results => R = Failed);
   function First_Failure (Results : Outcomes) return Check
     with Pre  => Has_Failure (Results),
          Post => Results (First_Failure'Result) = Failed
                  and then (for all C in Check =>
                              (if C < First_Failure'Result
                               then Results (C) /= Failed));

   --  SO before the first command. It is free while the chip is not
   --  selected; selected, it goes low as soon as the crystal runs.
   type SO_Finding is
     (Normal,
      Held_Low,          --  although the chip is not selected
      Held_High,         --  likewise
      Released,          --  selected, and nobody drives it
      Never_Low);        --  selected, and it is driven high for ever

   type Raw is new Byte;                      --  as the chip has sent it
   type Count is range 0 .. 65_535 with Size => 16;
   function Next (N : Count) return Count is
     (if N < Count'Last then N + 1 else N);

   type Register_Address is range 0 .. 16#2E#;
   type Register_Image is array (Register_Address) of Raw;
   --  Datasheet, "Configuration Register Details", column "Reset".
   Reset_Values : constant Register_Image :=
     (16#29#, 16#2E#, 16#3F#, 16#07#, 16#D3#, 16#91#, 16#FF#, 16#04#,
      16#45#, 16#00#, 16#00#, 16#0F#, 16#00#, 16#5E#, 16#C4#, 16#EC#,
      16#8C#, 16#22#, 16#02#, 16#22#, 16#F8#, 16#47#, 16#07#, 16#30#,
      16#04#, 16#36#, 16#6C#, 16#03#, 16#40#, 16#91#, 16#87#, 16#6B#,
      16#F8#, 16#56#, 16#10#, 16#A9#, 16#0A#, 16#20#, 16#0D#, 16#41#,
      16#00#, 16#59#, 16#7F#, 16#3F#, 16#88#, 16#31#, 16#0B#);
   --  From here on the datasheet says "for test only" or leaves the value to
   --  TI's software: a difference is reported, and is no failure.
   First_Unjudged : constant Register_Address := 16#27#;

   type Band_Point is range 0 .. 7;           --  2400 .. 2483 MHz
   type Calibration is record
      Channel, FSCAL3, FSCAL2, FSCAL1, State, VCO : Raw := 0;
   end record;
   type Calibrations is array (Band_Point) of Calibration;

   --  The chip's code for signal strength: dBm = Code / 2 - 72.
   type Strength is range -128 .. 127 with Size => 8;
   type Strengths is record
      Least   : Strength := Strength'Last;
      Average : Strength := 0;
      Most    : Strength := Strength'First;
   end record;
   type Band_Strengths is array (Band_Point) of Strengths;

   type Report is record
      Results        : Outcomes := (others => Not_Run);
      --  Answers
      SO             : SO_Finding := Normal;
      Rounds         : Count := 0;            --  of the three below
      Status_Errors  : Count := 0;
      Part_Errors    : Count := 0;
      Version_Errors : Count := 0;            --  differs from the first
      Status_Byte    : Raw := 0;              --  the last wrong one, or good
      Part           : Raw := 0;              --  likewise
      Version        : Raw := 0;              --  the first
      --  Memory
      Registers      : Register_Image := (others => 0);
      Reset_Errors   : Count := 0;
      Written        : Count := 0;            --  registers, all patterns
      Write_Errors   : Count := 0;
      Wrong_Bits     : Raw := 0;              --  over all of them
      Table_Errors   : Count := 0;            --  PATABLE
      Fill_Full      : Raw := 0;              --  TXBYTES with Fill_Size bytes
      Fill_Empty     : Raw := 0;              --  and flushed
      --  GDO0
      Toggles        : Count := 0;
      Low_Errors     : Count := 0;
      High_Errors    : Count := 0;
      --  Crystal, in ticks of the board's timer
      Ticks_Per_Ms   : Count := 0;
      Start_Ticks    : Count := 0;            --  to start again
      Clock_Periods  : Count := 0;            --  of the crystal / 192
      Clock_Ticks    : Count := 0;            --  for them; 0: no clock
      --  Synthesizer
      Points         : Calibrations := (others => <>);
      Lock_Errors    : Count := 0;            --  calibrations without lock
      State_Errors   : Count := 0;            --  did not get into reception
      Detector_High  : Count := 0;            --  lock detector, of 8
      --  Receiver
      Samples        : Count := 0;            --  in each part of the band
      Not_Receiving  : Count := 0;
      Band           : Band_Strengths := (others => <>);
   end record;

   Fill_Size : constant := 48;

   Format     : constant Byte := 1;
   Image_Size : constant := 182;
   subtype Image is Byte_Array (1 .. Image_Size);

   --  How many times the test has run since the EEPROM was erased, up to the
   --  limit: tells a new result from an old one.
   type Run_Number is range 1 .. 65_535 with Size => 16;

   function Encode (R : Report; Run : Run_Number) return Image;

   --  Mark, version, size and checksum are right. An image that was written
   --  only in part, or something else, is not valid.
   function Is_Valid (I : Image) return Boolean;
   function Run_Of (I : Image) return Run_Number;

end Radio_Report;
