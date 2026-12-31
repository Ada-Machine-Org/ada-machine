--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with Ada.Text_IO;
with Machine;      use Machine;
with Mock_CC2500;  use Mock_CC2500;
with Radio_Report; use Radio_Report;
with Radio_Rig;    use Radio_Rig;

package body Radio_Test_Checks
  with SPARK_Mode => Off     --  drives the non-SPARK Mock_CC2500
is
   Passed : Boolean;

   procedure Check (Name : String; Ok : Boolean; Detail : String := "") is
   begin
      Ada.Text_IO.Put_Line
        ((if Ok then "PASS  " else "FAIL  ") & "radio test: " & Name
         & (if Detail = "" then "" else ": " & Detail));
      Passed := Passed and then Ok;
   end Check;

   function Picture (Results : Outcomes) return String is
      S : String (1 .. 6);
   begin
      for C in Results'Range loop
         S (Radio_Report.Check'Pos (C) + 1) :=
           (case Results (C) is
               when Not_Run => '-', when Radio_Report.Passed => 'p',
               when Failed => 'F');
      end loop;
      return S;
   end Picture;

   R : Report;

   --  Want: one letter for each check.
   procedure Try (Name : String; Chip : Options; Want : String) is
   begin
      Insert (Chip);
      Checks.Run (R);
      Check (Name, Picture (R.Results) = Want and then Transmissions = 0
             and then Offences = 0,
             Picture (R.Results)
             & (if Picture (R.Results) = Want then "" else ", want " & Want)
             & (if Transmissions = 0 then "" else ", transmits")
             & (if Offences = 0 then ""
                else ", offences" & Offences'Image));
   end Try;

   procedure Also (Name : String; Ok : Boolean; Detail : String := "")
     renames Check;

   procedure Check_Good is
      Start : Nanoseconds;
   begin
      Insert ((others => <>));
      Start := Time;
      Checks.Run (R);
      Check ("a sound chip", Picture (R.Results) = "pppppp"
             and then Transmissions = 0 and then Offences = 0,
             Picture (R.Results) & Offences'Image);
      Also ("asleep afterwards", Is_Asleep);
      Also ("it takes 3 to 7 seconds",
            Time - Start in 3_000_000_000 .. 7_000_000_000,
            Nanoseconds'Image ((Time - Start) / 1_000_000) & " ms");
      Also ("its values",
            R.SO = Normal and then R.Rounds = 1_000 and then R.Part = 16#80#
            and then R.Version = 3 and then R.Status_Byte = 16#0F#
            and then R.Registers = Reset_Values and then R.Written = 144
            and then R.Fill_Full = 48 and then R.Fill_Empty = 0
            and then R.Toggles = 200 and then R.Start_Ticks in 280 .. 330
            and then R.Clock_Periods = 4_000 and then R.Detector_High = 8
            and then R.Samples = 256 and then R.Not_Receiving = 0,
            R.Start_Ticks'Image & R.Clock_Ticks'Image);
      --  4000 * 192 / 26 MHz = 29.5385 ms
      Also ("crystal within 100 ppm", R.Clock_Ticks in 59_071 .. 59_083,
            R.Clock_Ticks'Image);
      Also ("channels and calibration",
            R.Points (0).Channel = 0 and then R.Points (7).Channel = 252
            and then R.Points (0).FSCAL1 = 40
            and then R.Points (7).FSCAL1 = 9 and then R.Points (3).State = 1
            and then R.Points (3).VCO = 16#94#);
      Also ("a WiFi in parts 2 and 3 only",
            (for all P in Band_Point =>
               (R.Band (P).Most > -30) = (P in 1 .. 3))
            and then (for all P in Band_Point =>
                        R.Band (P).Least in -62 .. -58
                        and then R.Band (P).Average in -60 .. -45),
            R.Band (0).Average'Image & R.Band (2).Most'Image);
   end Check_Good;

   procedure Check_Broken is
   begin
      --  Answers
      Try ("no chip", (SO => Cut, others => <>), "F-----");
      Also ("nobody drives SO", R.SO = Released, R.SO'Image);
      Try ("SO shorted to GND", (SO => Stuck_Low, others => <>), "F-----");
      Also ("SO held low", R.SO = Held_Low, R.SO'Image);
      Try ("SO shorted to VCC", (SO => Stuck_High, others => <>), "F-----");
      Also ("SO held high", R.SO = Held_High, R.SO'Image);
      Try ("another chip", (Part => 0, others => <>), "F-----");
      Also ("its number", R.Part = 0 and then R.Part_Errors = 1_000
            and then R.Status_Errors = 0);
      Try ("a bit wrong now and then", (Flip_Every => 1_009, others => <>),
           "FFpppp");
      Also ("a few errors only", R.Status_Errors + R.Part_Errors
            + R.Version_Errors in 1 .. 40,
            Count'Image (R.Status_Errors + R.Part_Errors + R.Version_Errors));
      Try ("status byte wrong now and then",
           (Bad_Status_Every => 299, others => <>), "Fppppp");
      Also ("nothing else", R.Status_Errors in 1 .. 20
            and then R.Part_Errors = 0 and then R.Version_Errors = 0
            and then R.Status_Byte = 16#0B#, R.Status_Errors'Image);
      Try ("version wrong now and then",
           (Bad_Version_Every => 300, others => <>), "Fppppp");
      Also ("three times", R.Version_Errors = 3 and then R.Status_Errors = 0,
            R.Version_Errors'Image);
      Try ("another version", (Version => 7, others => <>), "pppppp");
      Also ("is reported", R.Version = 7);

      --  Memory
      Try ("a data bit stuck", (Stuck_Bits => 16#08#, others => <>),
           "pFpppp");
      Also ("which one", R.Wrong_Bits = 16#08# and then R.Reset_Errors > 0
            and then R.Write_Errors > 0, R.Wrong_Bits'Image);
      Try ("an address bit lost", (Address_Bit_Lost => True, others => <>),
           "pFpppp");
      Also ("two registers are one", R.Write_Errors > 0,
            R.Write_Errors'Image);
      Try ("a wrong reset value", (Bad_Register => 16#15#, others => <>),
           "pFpppp");
      Also ("one of 47", R.Reset_Errors = 1 and then R.Write_Errors = 0
            and then R.Registers (16#15#) = 16#43#);
      Try ("a wrong value for test only",
           (Bad_Register => 16#2A#, others => <>), "pppppp");
      Also ("is reported", R.Registers (16#2A#) = 16#7B#);
      Try ("a bad cell in PATABLE", (Has_Table_Fault => True, others => <>),
           "pFpppp");
      Try ("FIFO miscounts", (Has_FIFO_Fault => True, others => <>),
           "pFpppp");
      Also ("by one", R.Fill_Full = 47);
      Try ("FIFO is not flushed", (Flushes => False, others => <>),
           "pFpppp");

      --  GDO0
      Try ("GDO0 low", (GDO0 => Stuck_Low, others => <>), "ppF-pp");
      Also ("only high fails", R.Low_Errors = 0 and then R.High_Errors = 200);
      Try ("GDO0 high", (GDO0 => Stuck_High, others => <>), "ppF-pp");
      Also ("only low fails", R.Low_Errors = 200 and then R.High_Errors = 0);
      Try ("GDO0 not connected", (GDO0 => Cut, others => <>), "ppF-pp");

      --  Crystal
      Try ("no crystal", (Crystal_Starts => False, others => <>), "---F--");
      Also ("SO is driven high", R.SO = Never_Low, R.SO'Image);
      Try ("crystal does not start again",
           (Crystal_Restarts => False, others => <>), "pppF--");
      Try ("crystal 0.2 % fast", (Crystal_Hz => 26_052_000, others => <>),
           "pppFpp");
      Also ("measured", R.Clock_Ticks in 58_953 .. 58_965,
            R.Clock_Ticks'Image);
      Try ("crystal 0.2 % slow", (Crystal_Hz => 25_948_000, others => <>),
           "pppFpp");
      Try ("crystal 0.05 % fast", (Crystal_Hz => 26_013_000, others => <>),
           "pppppp");
      Try ("a crystal for 27 MHz", (Crystal_Hz => 27_000_000, others => <>),
           "pppFpp");

      --  Synthesizer
      Try ("no lock", (Locks => False, others => <>), "ppppFp");
      Also ("anywhere", R.Lock_Errors = 8 and then R.Detector_High = 0);
      Try ("no lock at the top", (Locks_Above => 200, others => <>),
           "ppppFp");
      Also ("two of eight", R.Lock_Errors = 2, R.Lock_Errors'Image);
      Try ("never in reception", (Receives => False, others => <>),
           "ppppFF");

      --  Receiver
      Try ("the same strength everywhere",
           (Strength => Same_Everywhere, others => <>), "pppppF");
      Try ("strengths below the noise", (Strength => Bottom, others => <>),
           "pppppF");
      Try ("strengths at the top", (Strength => Top, others => <>),
           "pppppF");
      Try ("a packet in the noise", (Packet_Every => 150, others => <>),
           "pppppp");
      Also ("is counted", R.Not_Receiving in 5 .. 20, R.Not_Receiving'Image);
      Try ("status registers torn now and then",
           (Tear_Every => 97, others => <>), "pppppp");
   end Check_Broken;

   procedure Check_Report is
      I     : Image;
      Other : Image;
      Caught : Boolean := True;
      Good  : Outcomes := (others => Radio_Report.Passed);
   begin
      Insert ((others => <>));
      Checks.Run (R);
      I := Encode (R, 258);
      Check ("the report has its mark and number",
             Is_Valid (I) and then Run_Of (I) = 258);
      --  The last value before the checksum: nothing was left out.
      Check ("it is complete",
             I (Image_Size - 2) = Byte'Mod (R.Band (7).Most)
             and then I (Image_Size - 3) = Byte'Mod (R.Band (7).Average)
             and then I (Image_Size - 4) = Byte'Mod (R.Band (7).Least)
             and then I (27) = Byte (R.Registers (0)));
      for N in I'Range loop
         for Bit in 0 .. 7 loop
            Other := I;
            Other (N) := Other (N) xor 2 ** Bit;
            Caught := Caught and then not Is_Valid (Other);
         end loop;
      end loop;
      Check ("every wrong bit is noticed", Caught);
      Check ("an erased EEPROM holds none",
             not Is_Valid ((others => 16#FF#))
             and then not Is_Valid ((others => 0)));

      Radio_Rig.EEPROM := (others => 16#FF#);
      Radio_Rig.Writes := 0;
      Store.Save (R);
      Check ("the first run is number 1",
             Is_Valid (Radio_Rig.EEPROM (1 .. Image_Size))
             and then Run_Of (Radio_Rig.EEPROM (1 .. Image_Size)) = 1
             and then Radio_Rig.Writes in 100 .. Image_Size
             and then (for all B of Radio_Rig.EEPROM (Image_Size + 1 .. 1_024)
                         => B = 16#FF#)
             and then Mistakes = 0);
      Radio_Rig.Writes := 0;
      Store.Save (R);
      Check ("the second is number 2, and writes only what differs",
             Run_Of (Radio_Rig.EEPROM (1 .. Image_Size)) = 2
             and then Is_Valid (Radio_Rig.EEPROM (1 .. Image_Size))
             and then Radio_Rig.Writes in 2 .. 3, Radio_Rig.Writes'Image);
      Radio_Rig.EEPROM (100) := Radio_Rig.EEPROM (100) xor 1;
      Store.Save (R);
      Check ("after a partial one it starts at 1",
             Run_Of (Radio_Rig.EEPROM (1 .. Image_Size)) = 1);
      Radio_Rig.EEPROM (1 .. Image_Size) := Encode (R, Run_Number'Last);
      Store.Save (R);
      Check ("the number stays at its end",
             Run_Of (Radio_Rig.EEPROM (1 .. Image_Size)) = Run_Number'Last);

      Check ("verdict", All_Passed (Good) and then not Has_Failure (Good));
      Good (Receiver) := Failed;
      Good (GDO0_Line) := Failed;
      Good (Crystal) := Not_Run;
      Check ("first failure", Has_Failure (Good) and then not All_Passed (Good)
             and then First_Failure (Good) = GDO0_Line);
      Good := (Receiver => Failed, others => Radio_Report.Passed);
      Check ("last check", First_Failure (Good) = Receiver);
   end Check_Report;

   procedure Run (All_Ok : out Boolean) is
   begin
      Passed := True;
      Check_Good;
      Check_Broken;
      Check_Report;
      All_Ok := Passed;
   end Run;

end Radio_Test_Checks;
