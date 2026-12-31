--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with Ada.Text_IO; use Ada.Text_IO;
with FrSky.D8.Protocol, FrSky.D16.Protocol, FrSky.LR12.Protocol;
with FrSky.Auto.Protocol;
with FrSky.Generic_Protocol;
with Binding_Store, Failsafe_Store;
with FrSky.Failsafe;
with Machine; use Machine;
with Machine.Blocking.Record_Rules, Machine.Blocking.Record_Store;
with Mock_NVM;

package body Store_Checks
  with SPARK_Mode => Off     --  drives the non-SPARK Mock_NVM
is
   Ok_So_Far : Boolean := True;

   procedure Check (Name : String; Ok : Boolean; Got : String := "") is
   begin
      Put_Line ((if Ok then "PASS  " else "FAIL  ") & "Store: " & Name
                & (if Got = "" then "" else ": got" & Got));
      Ok_So_Far := Ok_So_Far and then Ok;
   end Check;

   ---------------------
   -- The store alone --
   ---------------------

   type Level is range 0 .. 200;
   type Settings is record
      Upper, Lower : Level := 0;
      Name         : Byte_Array (1 .. 3) := (others => 0);
   end record;

   type Image_Index is range 0 .. 4;
   type Image is array (Image_Index) of Byte;
   function To_Image (S : Settings) return Image is
     (Byte (S.Upper), Byte (S.Lower), S.Name (1), S.Name (2), S.Name (3));
   procedure From_Image (I     : Image;
                         S     : in out Settings;
                         Valid : out Boolean) is
   begin
      Valid := I (0) <= 200 and then I (1) <= 200;
      if Valid then
         S := (Level (I (0)), Level (I (1)), (I (2), I (3), I (4)));
      end if;
   end From_Image;

   --  Two places of 9 bytes, which take the memory to its last byte.
   type Address is range 0 .. 22;
   First : constant := 5;
   package Chip is new Mock_NVM (Address);
   use type Chip.Contents;

   Calls : Natural := 0;
   procedure Count_Call is
   begin
      Calls := Calls + 1;
   end Count_Call;

   package Store is new Machine.Blocking.Record_Store
     (Chip.Memory, First, 16#A7#, Settings, Image_Index, Image,
      To_Image, From_Image, Count_Call);
   package Other_Format is new Machine.Blocking.Record_Store
     (Chip.Memory, First, 16#A8#, Settings, Image_Index, Image,
      To_Image, From_Image);
   use type Store.Outcome, Other_Format.Outcome;

   pragma Warnings (Off, "formal parameter * is not referenced");
   procedure Refuse_All (I     : Image;
                         S     : in out Settings;
                         Valid : out Boolean) is
   begin
      Valid := False;
   end Refuse_All;
   pragma Warnings (On, "formal parameter * is not referenced");
   package Refusing is new Machine.Blocking.Record_Store
     (Chip.Memory, First, 16#A7#, Settings, Image_Index, Image,
      To_Image, Refuse_All);
   use type Refusing.Outcome;

   --  A record for each number; successive ones differ in every byte.
   function Sample (N : Natural) return Settings is
     (Upper => Level (N mod 201), Lower => Level ((3 * N + 1) mod 201),
      Name  => (Byte (N mod 256), Byte ((N + 85) mod 256),
                Byte (N * 7 mod 256)));

   function Load_Is (S : Settings) return Boolean is
      Got : Settings;
      R   : Store.Outcome;
   begin
      Store.Load (Got, R);
      return R = Store.Found and then Got = S;
   end Load_Is;

   function Finds_None return Boolean is
      Got : Settings;
      R   : Store.Outcome;
   begin
      Store.Load (Got, R);
      return R = Store.None;
   end Finds_None;

   procedure Save (S : Settings; Ok : in out Boolean) is
      Stored : Boolean;
   begin
      Store.Save (S, Stored);
      Ok := Ok and then Stored;
   end Save;

   --  Numbers without a pattern, the same in every run.
   Seed : Long_Long_Integer := 1;
   function Random_Byte return Byte is
   begin
      Seed := (Seed * 48_271) mod 2_147_483_647;
      return Byte (Seed / 1_000 mod 256);
   end Random_Byte;

   procedure Check_Empty is
      Ok : Boolean := True;
   begin
      Check ("an erased memory has no record", Finds_None);
      for Fill in Byte loop
         Chip.Cells := (others => Fill);
         Ok := Ok and then Finds_None;
      end loop;
      Check ("nor has one full of the same byte, whichever", Ok);
      Ok := True;
      for N in 1 .. 20_000 loop
         for C of Chip.Cells loop
            C := Random_Byte;
         end loop;
         Ok := Ok and then Finds_None;
      end loop;
      Check ("nor 20000 memories full of rubbish", Ok);
      Save (Sample (9), Ok);
      Check ("and a record can be saved there",
             Ok and then Load_Is (Sample (9)));
   end Check_Empty;

   procedure Check_Sequence is
      Ok     : Boolean := True;
      Before : Chip.Contents;
      Most   : Natural := 0;
      Spared : Boolean := True;
      Alike  : Boolean := True;
   begin
      Chip.Cells := (others => 16#FF#);
      Calls := 0;
      for N in 1 .. 1_000 loop
         Before := Chip.Cells;
         Chip.Writes := 0;
         Save (Sample (N), Ok);
         Ok := Ok and then Load_Is (Sample (N));
         Most := Natural'Max (Most, Chip.Writes);
         --  The place that this Save was not for.
         Spared := Spared
           and then (Chip.Cells (First .. First + 8)
                     = Before (First .. First + 8)
                     or else Chip.Cells (First + 9 .. First + 17)
                             = Before (First + 9 .. First + 17));
         Chip.Writes := 0;
         Save (Sample (N), Ok);
         Alike := Alike and then Chip.Writes = 0;
      end loop;
      Check ("1000 records in turn: each one is what Load returns", Ok);
      Check ("every Save leaves the record before alone", Spared);
      Check ("at most 10 writes for a place of 9 bytes", Most <= 10,
             Most'Image);
      Check ("saving the same again writes nothing", Alike);
      declare
         S : Settings := Sample (999);          --  where the next one goes
      begin
         S.Upper := (if S.Upper = 0 then 1 else 0);
         Chip.Writes := 0;
         Save (S, Ok);
         Check ("one byte of the image is other than before in that place: at "
                & "most 5 writes", Ok and then Chip.Writes in 3 .. 5,
                Chip.Writes'Image);
      end;
      Check ("nothing outside of the two places is written",
             (for all A in Address =>
                A in First .. First + 17 or else Chip.Cells (A) = 16#FF#));
      Check ("the watchdog is served after every step", Calls = 11 * 1_001,
             Calls'Image);
      Check ("the memory is never touched while it is busy", Chip.Mistakes = 0,
             Chip.Mistakes'Image);
   end Check_Sequence;

   --  The memory after so many saves.
   function Whole (Saves : Natural) return Chip.Contents is
      Before : constant Chip.Contents := Chip.Cells;
      Ok     : Boolean := True;
   begin
      return After : Chip.Contents do
         Chip.Cells := (others => 16#FF#);
         for N in 1 .. Saves loop
            Save (Sample (N), Ok);
         end loop;
         After := Chip.Cells;
         Chip.Cells := Before;
      end return;
   end Whole;

   procedure Check_Power_Loss is
      Old_Or_New, Goes_On : Boolean := True;
      Marked              : Boolean := True;
      Target              : Address;
      Losses              : Natural := 0;
      Old_Left, New_There : Natural := 0;
      Start               : Chip.Contents;
      Left                : Natural;
      Ignored             : Boolean;
      Done                : Boolean;
   begin
      --  Before 0: nothing is stored yet. Then every turn in each place.
      for Saves in 0 .. 7 loop
         Chip.Cells := (others => 16#FF#);
         Chip.Power_Up;
         Done := True;
         for N in 1 .. Saves loop
            Save (Sample (N), Done);
         end loop;
         Start := Chip.Cells;
         Target := (if Saves mod 2 = 0 then First else First + 9);
         for Torn in Byte loop
            Left := 0;
            loop
               Chip.Cells := Start;
               Chip.Power_Up;
               Chip.Fail_After (Left, Torn);
               Store.Save (Sample (Saves + 1), Ignored);
               exit when not Chip.Has_Failed;
               Chip.Power_Up;
               Losses := Losses + 1;
               --  The checksum alone would let a mixture pass now and then.
               if Left > 0 and then Chip.Cells (Target) /= 0 then
                  Marked := Marked and then Chip.Cells (Target) = Torn
                    and then Chip.Cells (Target + 1 .. Target + 8)
                             = Whole (Saves + 1) (Target + 1 .. Target + 8);
               end if;
               if Load_Is (Sample (Saves + 1)) then
                  New_There := New_There + 1;
               elsif (if Saves = 0 then Finds_None
                      else Load_Is (Sample (Saves)))
               then
                  Old_Left := Old_Left + 1;
               else
                  Old_Or_New := False;
               end if;
               Save (Sample (99), Done);
               Goes_On := Goes_On and then Done and then Load_Is (Sample (99));
               Left := Left + 1;
            end loop;
            Old_Or_New := Old_Or_New and then Left in 8 .. 10
              and then Load_Is (Sample (Saves + 1));
         end loop;
      end loop;
      Check ("power lost during every write, that byte with every value: the "
             & "old record or the new one", Old_Or_New,
             Losses'Image & " losses," & Old_Left'Image & " old,"
             & New_There'Image & " new");
      Check ("... what is half written has no turn", Marked);
      Check ("... both occur", Old_Left > 0 and then New_There > 0);
      Check ("... and the next Save works", Goes_On);
   end Check_Power_Loss;

   procedure Check_Checksum is
      use Machine.Blocking.Record_Rules;

      --  As the polynomial says it, bit by bit.
      function Slowly (C : Checksum; Data : Byte) return Checksum is
         R : Checksum := C xor (Checksum (Data) * 256);
      begin
         for Bit in 1 .. 8 loop
            R := (if R >= 16#8000# then (R * 2) xor 16#1021# else R * 2);
         end loop;
         return R;
      end Slowly;
      C       : Checksum := Machine.Blocking.Record_Rules.Start;
      Ok      : Boolean := True;
      Swapped : Byte;
   begin
      for Digit in Byte range 16#31# .. 16#39# loop
         C := Update (C, Digit);
      end loop;
      Check ("checksum of ""123456789"" as published for this CRC",
             C = 16#29B1#);
      for Sum in Checksum loop
         for Data in Byte range 0 .. 3 loop
            Ok := Ok
              and then Update (Sum, Data * 85) = Slowly (Sum, Data * 85);
         end loop;
      end loop;
      Check ("... and from every sum on as the polynomial says", Ok);
      Chip.Cells := (others => 16#FF#);
      Save (Sample (1), Ok);
      for A in Address range First + 2 .. First + 5 loop
         Swapped := Chip.Cells (A);
         Chip.Cells (A) := Chip.Cells (A + 1);
         Chip.Cells (A + 1) := Swapped;
         Ok := Ok and then Finds_None;
         Chip.Cells (A + 1) := Chip.Cells (A);
         Chip.Cells (A) := Swapped;
      end loop;
      Check ("two bytes exchanged: no record",
             Ok and then Load_Is (Sample (1)));
   end Check_Checksum;

   procedure Check_Damage is
      Ok, Falls_Back : Boolean := True;
      Start, One     : Chip.Contents;
   begin
      Chip.Power_Up;
      for Saves in 2 .. 7 loop
         Chip.Cells := (others => 16#FF#);
         for N in 1 .. Saves loop
            Save (Sample (N), Ok);
         end loop;
         Start := Chip.Cells;
         for A in Address range First .. First + 17 loop
            for Change in Byte range 1 .. 255 loop
               Chip.Cells := Start;
               Chip.Cells (A) := Start (A) xor Change;
               if (A < First + 9) = (Saves mod 2 = 1) then     --  the last one
                  Falls_Back := Falls_Back
                    and then Load_Is (Sample (Saves - 1));
               else
                  Falls_Back := Falls_Back and then Load_Is (Sample (Saves));
               end if;
            end loop;
         end loop;
      end loop;
      Check ("any byte damaged in any way: the last intact record",
             Ok and then Falls_Back);
      Ok := True;
      One := Start;
      for A in Address range First .. First + 8 loop
         for B in Address range First + 9 .. First + 17 loop
            Chip.Cells := One;
            Chip.Cells (A) := One (A) xor 16#10#;
            Chip.Cells (B) := One (B) xor 16#01#;
            Ok := Ok and then Finds_None;
         end loop;
      end loop;
      Check ("a byte damaged in both records: none", Ok);
   end Check_Damage;

   procedure Check_Wear is
      Told, Kept, Ok : Boolean := True;
      Refusals       : Natural := 0;
      Stored         : Boolean;
      Start          : Chip.Contents;
   begin
      for Saves in 1 .. 6 loop
         Chip.Worn := (others => False);
         Chip.Cells := (others => 16#FF#);
         for N in 1 .. Saves loop
            Save (Sample (N), Ok);
         end loop;
         Start := Chip.Cells;
         for A in Address range First .. First + 17 loop
            Chip.Cells := Start;
            Chip.Worn := (others => False);
            Chip.Worn (A) := True;
            Store.Save (Sample (Saves + 1), Stored);
            Told := Told
              and then (Stored = Load_Is (Sample (Saves + 1)));
            if not Stored then
               Refusals := Refusals + 1;
               Kept := Kept and then Load_Is (Sample (Saves));
            end if;
         end loop;
      end loop;
      Chip.Worn := (others => False);
      Check ("a byte that is worn out: Save tells",
             Ok and then Told and then Refusals > 0,
             Refusals'Image & " times");
      Check ("... and the record before is still there", Kept);
   end Check_Wear;

   procedure Check_Formats is
      Got    : Settings;
      Ok     : Boolean := True;
      Stored : Boolean;
      R      : Refusing.Outcome;
      O      : Other_Format.Outcome;
   begin
      Chip.Cells := (others => 16#FF#);
      Save (Sample (1), Ok);
      Save (Sample (2), Ok);
      Refusing.Load (Got, R);
      Check ("the application rejects the last record: told apart from none",
             Ok and then R = Refusing.Refused);
      Other_Format.Load (Got, O);
      Check ("a record of another format is none", O = Other_Format.None);
      Other_Format.Save (Sample (3), Stored);
      Other_Format.Load (Got, O);
      Check ("... and can be replaced", Stored and then O = Other_Format.Found
             and then Got = Sample (3));
   end Check_Formats;

   procedure Check_Steps is
      use type Store.Progress;
      W       : Store.Saving;
      Ok      : Boolean := True;
      One     : Boolean := True;
      Old     : Boolean := True;
      New_One : Boolean := False;
      Steps   : Natural := 0;
      Writes  : Natural;
      Before  : Chip.Contents;
   begin
      Check ("in steps: nothing is going on at first",
             Store.State_Of (W) /= Store.Busy);
      Chip.Cells := (others => 16#FF#);
      Chip.Power_Up;
      Save (Sample (1), Ok);
      Save (Sample (2), Ok);
      Before := Chip.Cells;
      Chip.Writes := 0;
      Store.Begin_Save (W, Sample (3));
      Check ("... the beginning writes nothing",
             Store.State_Of (W) = Store.Busy and then Chip.Writes = 0
             and then Chip.Cells = Before);
      while Store.State_Of (W) = Store.Busy and then Steps < 1_000 loop
         Writes := Chip.Writes;
         Store.Step (W);
         Steps := Steps + 1;
         One := One and then Chip.Writes <= Writes + 1;
         if Load_Is (Sample (3)) then
            New_One := True;
         else
            Old := Old and then not New_One and then Load_Is (Sample (2));
         end if;
      end loop;
      Check ("... one byte at a time, and the old record until the last one",
             Ok and then One and then Old and then Steps = 11,
             Steps'Image & " steps");
      Check ("... then the new one",
             Store.State_Of (W) = Store.Stored and then Load_Is (Sample (3)));

      --  No waiting: without the question whether it is ready, the mock would
      --  stay busy for ever, and a Step that writes would be a mistake.
      Store.Begin_Save (W, Sample (4));
      Store.Step (W);
      Writes := Chip.Writes;
      Store.Step (W);
      Store.Step (W);
      Check ("... a step does nothing while the memory is busy",
             Chip.Writes = Writes and then Chip.Mistakes = 0);

      --  Given up in the middle, for example by a reset.
      for N in 1 .. 12 loop
         Store.Step (W);
      end loop;
      Ok := Store.State_Of (W) = Store.Busy and then Load_Is (Sample (3));
      Save (Sample (5), Ok);
      Check ("... broken off: the old record, and the next Save works",
             Ok and then Load_Is (Sample (5)));

      Chip.Writes := 0;
      Store.Begin_Save (W, Sample (5));
      Check ("... nothing to do for what is there already",
             Store.State_Of (W) = Store.Stored and then Chip.Writes = 0);

      Chip.Worn (First + 3) := True;
      Chip.Worn (First + 12) := True;
      Store.Begin_Save (W, Sample (6));
      while Store.State_Of (W) = Store.Busy loop
         Store.Step (W);
      end loop;
      Chip.Worn := (others => False);
      Check ("... a worn byte is noticed",
             Store.State_Of (W) = Store.Failed and then Load_Is (Sample (5)));
   end Check_Steps;

   ------------------
   -- The bindings --
   ------------------

   use FrSky;

   type EEPROM_Address is range 0 .. 1_023;
   package EEPROM is new Mock_NVM (EEPROM_Address);
   use type EEPROM.Contents;

   --  The EEPROM as the firmware of before the record store left it. The
   --  binding is one of a transmitter that does not exist.
   function Old_Format (F : Family) return EEPROM.Contents is
      Size : constant EEPROM_Address := (if F = Family_D8 then 51 else 53);
      Sum  : Byte := 16#55#;
   begin
      return C : EEPROM.Contents := (others => 16#FF#) do
         C (0) := (if F = Family_D8 then 16#D8# else 16#16#);
         C (1) := 16#1A#;
         C (2) := 16#9C#;
         C (3) := 16#FB#;                               --  minus 5
         for H in EEPROM_Address range 0 .. 46 loop
            C (4 + H) := Byte ((H * 53 + 7) mod 235);
         end loop;
         if F = Family_D16 then
            C (51) := 16#04#;                 --  EU, channels 9 .. 16
            C (52) := 21;
         end if;
         for A in 0 .. Size - 1 loop
            Sum := Sum + C (A);
         end loop;
         C (Size) := Sum;
      end return;
   end Old_Format;

   function Is_Expected (B : Binding) return Boolean is
     (B.Id = (16#1A#, 16#9C#) and then B.Offset = -5
      and then
        (for all H in Hop_Index =>
           B.Hops (H) = Radio_Channel ((Integer (H) * 53 + 7) mod 235)));

   generic
      Name : String;
      with package Protocol is new FrSky.Generic_Protocol (<>);
      Speaks : Family;
   procedure Check_Bindings;

   procedure Check_Bindings is
      --  Named here, since GNAT no longer finds them in Protocol once that
      --  is a parameter of Store.
      function Family_Of (D : Protocol.Details) return Family
        renames Protocol.Family_Of;
      function To_Image (D : Protocol.Details) return Details_Image
        renames Protocol.To_Image;

      Served : Natural := 0;
      procedure Serve is
      begin
         Served := Served + 1;
      end Serve;
      package Store is new Binding_Store (Protocol, EEPROM.Memory, Serve);
      use type Protocol.Full_Binding;

      procedure Check (What : String; Ok : Boolean; Got : String := "") is
      begin
         Store_Checks.Check (Name & ": " & What, Ok, Got);
      end Check;

      Old, B, Next : Protocol.Full_Binding;
      Valid        : Boolean;
      Ok           : Boolean := True;
      Start        : constant EEPROM.Contents := Old_Format (Speaks);
      Left         : Natural := 0;
      Last         : constant EEPROM_Address :=
        (if Speaks = Family_D8 then 51 else 53);
   begin
      EEPROM.Cells := (others => 16#FF#);
      Store.Load (B, Valid);
      Check ("an erased EEPROM has no binding", not Valid);

      EEPROM.Cells := Start;
      EEPROM.Writes := 0;
      Store.Load (Old, Valid);
      Check ("a binding in the old format is read, and nothing written",
             Valid and then Is_Expected (Old.Common)
             and then Family_Of (Old.Details) = Speaks
             and then EEPROM.Writes = 0);
      if Speaks = Family_D16 then
         Check ("... with its details",
                To_Image (Old.Details) = (16#04#, 21));
      end if;

      for A in 0 .. Last loop
         for Bit in 0 .. 7 loop
            EEPROM.Cells := Start;
            EEPROM.Cells (A) := Start (A) xor 2 ** Bit;
            Store.Load (B, Valid);
            Ok := Ok and then not Valid;
         end loop;
      end loop;
      Check ("... not if a bit of it is wrong", Ok);

      Next := Old;
      Next.Common.Id := (16#77#, 16#01#);
      Next.Common.Offset := 127;
      Next.Common.Hops (0) := 255;
      Next.Common.Hops (46) := 0;
      Ok := True;
      loop
         EEPROM.Cells := Start;
         EEPROM.Power_Up;
         EEPROM.Fail_After (Left, Torn => 16#02#);
         Store.Save (Next, Valid);
         exit when not EEPROM.Has_Failed;
         EEPROM.Power_Up;
         Store.Load (B, Valid);
         Ok := Ok and then Valid and then (B = Old or else B = Next);
         Left := Left + 1;
      end loop;
      Check ("power lost during any write of the first Save: the old binding "
             & "or the new one", Ok, Left'Image & " writes");
      EEPROM.Power_Up;
      Store.Load (B, Valid);
      Check ("the new one is read then", Valid and then B = Next);
      Check ("... and the old format still there for the earlier firmware",
             EEPROM.Cells (0 .. 63) = Start (0 .. 63));
      Check ("... and nothing behind the two records",
             (for all A in EEPROM_Address range 16#40# + 2 * 57 .. 1_023 =>
                EEPROM.Cells (A) = 16#FF#));

      Ok := True;
      Served := 0;
      for O in Frequency_Offset loop
         B := Next;
         B.Common.Offset := O;
         Store.Save (B, Valid);
         Ok := Ok and then Valid;
         Store.Load (Old, Valid);
         Ok := Ok and then Valid and then Old = B;
      end loop;
      Check ("every frequency offset comes back", Ok);
      Check ("the watchdog is served", Served >= 256 * 57, Served'Image);
      Check ("the EEPROM is never touched while it is busy",
             EEPROM.Mistakes = 0, EEPROM.Mistakes'Image);
   end Check_Bindings;

   --  The settings for the failsafe, as the firmware uses the store: Step
   --  with every packet, Clear for a new binding.
   procedure Check_Failsafe is
      package Protocol renames FrSky.Auto.Protocol;
      package Failsafe renames FrSky.Failsafe;
      use type Failsafe.Setting_Banks;

      procedure Nothing is null;
      package Bindings is new Binding_Store
        (FrSky.Auto.Protocol, EEPROM.Memory, Nothing);
      package Store is new Failsafe_Store
        (FrSky.Auto.Protocol, EEPROM.Memory, Nothing);
      None : constant Failsafe.Setting_Banks := (others => Failsafe.All_Off);

      --  A set of its own for each number, with every kind of setting.
      function Sample (N : Natural) return Failsafe.Setting_Banks is
         R : Natural := N;
      begin
         return S : Failsafe.Setting_Banks do
            for B in Bank loop
               for C in Channel loop
                  R := (R mod 7_875 * 421 + 1_663) mod 7_875;
                  S (B) (C) :=
                    (case R mod 5 is
                        when 0 => Failsafe.No_Pulses,
                        when 1 => Failsafe.Hold_Last,
                        when others =>
                          FrSky.Shortest + FrSky.Pulse (R / 5 mod 2_101));
               end loop;
            end loop;
         end return;
      end Sample;

      procedure Check (What : String; Ok : Boolean; Got : String := "") is
      begin
         Store_Checks.Check ("failsafe: " & What, Ok, Got);
      end Check;

      Mine, Other  : Protocol.Full_Binding;
      Got          : Failsafe.Setting_Banks;
      Valid        : Boolean;
      Ok, One      : Boolean := True;
      Old, Written : Natural := 0;
      Before       : EEPROM.Contents;

      function Load_Is (B : Protocol.Full_Binding;
                        S : Failsafe.Setting_Banks) return Boolean is
      begin
         Store.Load (B, Got);
         return Got = S;
      end Load_Is;

      --  The steps for one save, with the memory getting ready in between.
      Whole : constant := 400;
      procedure Step (Times : Natural) is
      begin
         for N in 1 .. Times loop
            Written := EEPROM.Writes;
            Store.Step;
            One := One and then EEPROM.Writes <= Written + 1;
         end loop;
      end Step;
   begin
      EEPROM.Cells := Old_Format (Family_D16);
      EEPROM.Power_Up;
      EEPROM.Mistakes := 0;
      Bindings.Load (Mine, Valid);
      Bindings.Save (Mine, Valid);
      Before := EEPROM.Cells;
      Check ("none stored: all off", Load_Is (Mine, None));
      EEPROM.Writes := 0;
      Store.Clear;
      Check ("none stored: nothing to clear", EEPROM.Writes = 0);

      Store.Keep (Mine, Sample (1));
      Check ("Keep writes nothing", EEPROM.Writes = 0);
      Step (Whole);
      Check ("stored in steps of one byte at most",
             One and then EEPROM.Writes in 38 .. 42
             and then Load_Is (Mine, Sample (1)), EEPROM.Writes'Image);
      Check ("... between 16#C0# and 16#111#, the binding left alone",
             EEPROM.Cells (0 .. 16#BF#) = Before (0 .. 16#BF#)
             and then EEPROM.Cells (16#112# .. 1_023)
                      = Before (16#112# .. 1_023));

      --  A change with every packet.
      EEPROM.Writes := 0;
      for N in 2 .. 3 * Store.Pause loop
         Store.Keep (Mine, Sample (N));
         Step (1);
      end loop;
      Check ("changed with every packet for three pauses: three saves",
             EEPROM.Writes in 80 .. 3 * 42, EEPROM.Writes'Image);
      Old := 3 * Store.Pause;
      Step (Store.Pause + Whole);
      Check ("... and the last change is stored in the end",
             Load_Is (Mine, Sample (Old)));
      Step (Store.Pause);
      EEPROM.Writes := 0;
      Store.Keep (Mine, Sample (Old));
      Step (Whole);
      Check ("the same again: nothing is written", EEPROM.Writes = 0);

      --  Whose they are.
      Other := Mine;
      Other.Common.Id.A := Mine.Common.Id.A + 1;
      Ok := Load_Is (Other, None);
      Other := Mine;
      Other.Common.Id.B := Mine.Common.Id.B + 1;
      Ok := Ok and then Load_Is (Other, None);
      Other := Mine;
      Other.Details.As_D16.Number := FrSky.D16.Receiver_Number'Last;
      Ok := Ok and then Load_Is (Other, None);
      Other := Mine;
      Other.Details := (Speaks => Family_D8, others => <>);
      Ok := Ok and then Load_Is (Other, None);
      Other := Mine;
      Other.Common.Offset := 9;
      Check ("not for another transmitter, receiver number or protocol",
             Ok and then Load_Is (Mine, Sample (Old))
             and then Load_Is (Other, Sample (Old)));

      --  The supply fails while a changed set is written.
      Step (Store.Pause + Whole);
      Before := EEPROM.Cells;
      Ok := True;
      One := False;
      for Left in 0 .. 45 loop
         EEPROM.Cells := Before;
         EEPROM.Power_Up;
         EEPROM.Fail_After (Left, Torn => 16#03#);
         Store.Keep (Mine, Sample (77));
         Step (Store.Pause + Whole);
         EEPROM.Power_Up;
         Ok := Ok and then (Load_Is (Mine, Sample (Old))
                            or else Load_Is (Mine, Sample (77)));
         One := One or else Load_Is (Mine, Sample (Old));
      end loop;
      Check ("power lost during any write: the old set or the new one",
             Ok and then One and then Load_Is (Mine, Sample (77)));

      Store.Keep (Mine, Sample (78));
      Step (30);                               --  not at its end yet
      Store.Clear;
      Check ("bound anew: cleared, also what was being written",
             Load_Is (Mine, None));
      Step (2 * Store.Pause);
      Check ("... and it does not come back", Load_Is (Mine, None));
      EEPROM.Worn (16#C0# .. 16#111#) := (others => True);
      Store.Keep (Mine, Sample (79));
      Step (2 * Store.Pause);
      EEPROM.Worn := (others => False);
      Check ("a worn memory: no settings, and no endless trying",
             Load_Is (Mine, None));
      Check ("the EEPROM is never touched while it is busy",
             EEPROM.Mistakes = 0, EEPROM.Mistakes'Image);

      --  A record as another program could have made it, with this value for
      --  every channel and a right checksum.
      declare
         use Machine.Blocking.Record_Rules;

         procedure Make_Record (High, Low : Byte) is
            Sum : Checksum := Machine.Blocking.Record_Rules.Start;
            E   : constant Details_Image :=
              FrSky.Auto.To_Image (Mine.Details);
         begin
            EEPROM.Cells (16#C0# .. 16#C6#) :=
              (1, 16#F5#, To_Tag (Family_D16), Byte (Mine.Common.Id.A),
               Byte (Mine.Common.Id.B), E (1), E (2));
            for N in EEPROM_Address range 0 .. 15 loop
               EEPROM.Cells (16#C7# + 2 * N) := High;
               EEPROM.Cells (16#C8# + 2 * N) := Low;
            end loop;
            for A in EEPROM_Address range 16#C0# .. 16#E6# loop
               Sum := Update (Sum, EEPROM.Cells (A));
            end loop;
            EEPROM.Cells (16#E7#) := Byte (Sum / 256);
            EEPROM.Cells (16#E8#) := Byte (Sum mod 256);
         end Make_Record;

         Longest : constant Natural := Natural (FrSky.Longest);
         All_Of  : Failsafe.Setting_Banks;
      begin
         EEPROM.Cells := (others => 16#FF#);
         Ok := True;
         for V in Natural range 0 .. 65_535 loop
            Make_Record (Byte (V / 256), Byte (V mod 256));
            Store.Load (Mine, All_Of);
            Ok := Ok and then
              (if V = 1 or else V in 1_200 .. Longest
               then (for all B in Bank =>
                       (for all C in Channel =>
                          Natural (All_Of (B) (C)) = V))
               else All_Of = None);
         end loop;
         Check ("a value that is no setting: none of them is used", Ok);
      end;
   end Check_Failsafe;

   --  What one firmware has stored, another one loads.
   generic
      Name : String;
      with package Writer is new FrSky.Generic_Protocol (<>);
      with package Reader is new FrSky.Generic_Protocol (<>);
      Speaks : Family;                             --  the writer's binding
      Is_For_Reader : Boolean;
   procedure Check_Exchange;

   procedure Check_Exchange is
      function To_Image (D : Writer.Details) return Details_Image
        renames Writer.To_Image;
      function To_Image (D : Reader.Details) return Details_Image
        renames Reader.To_Image;
      procedure Nothing is null;
      package From is new Binding_Store (Writer, EEPROM.Memory, Nothing);
      package To is new Binding_Store (Reader, EEPROM.Memory, Nothing);
      B        : Writer.Full_Binding;
      Got      : Reader.Full_Binding;
      Old, Now : Boolean;
      Stored   : Boolean;
   begin
      EEPROM.Cells := Old_Format (Speaks);
      To.Load (Got, Old);
      Old := Old = Is_For_Reader
        and then (if Is_For_Reader then Is_Expected (Got.Common));
      From.Load (B, Now);
      B.Common.Offset := 3;
      From.Save (B, Stored);
      To.Load (Got, Now);
      Now := Now = Is_For_Reader
        and then (if Is_For_Reader
                  then Got.Common.Id = B.Common.Id
                    and then Got.Common.Offset = 3
                    and then Got.Common.Hops = B.Common.Hops
                    and then To_Image (Got.Details)
                             = To_Image (B.Details));
      if not Is_For_Reader then
         --  An old binding that the reader could use, but not the last one.
         EEPROM.Cells (0 .. 63) := Old_Format (Family_D8) (0 .. 63);
         To.Load (Got, Old);
         Old := not Old;
      end if;
      Check (Name & ", in both formats", Old and then Stored and then Now);
   end Check_Exchange;

   --  LR12 is younger than the record store: it has no old format. The EEPROM
   --  is that of a receiver bound with D16 by the earlier firmware, which then
   --  gets bound with LR12.
   procedure Check_LR12 is
      Served : Natural := 0;
      procedure Serve is
      begin
         Served := Served + 1;
      end Serve;
      package Auto_Store is new Binding_Store
        (FrSky.Auto.Protocol, EEPROM.Memory, Serve);
      package LR12_Store is new Binding_Store
        (FrSky.LR12.Protocol, EEPROM.Memory, Serve);
      package D16_Store is new Binding_Store
        (FrSky.D16.Protocol, EEPROM.Memory, Serve);
      use type FrSky.Auto.Protocol.Full_Binding;
      use type FrSky.LR12.Receiver_Number;

      Old, A, Next : FrSky.Auto.Protocol.Full_Binding;
      Alone        : FrSky.LR12.Protocol.Full_Binding;
      D16          : FrSky.D16.Protocol.Full_Binding;
      Start        : constant EEPROM.Contents := Old_Format (Family_D16);
      Valid        : Boolean;
      Ok           : Boolean := True;
      Left         : Natural := 0;
   begin
      EEPROM.Cells := Start;
      LR12_Store.Load (Alone, Valid);
      Check ("LR12 alone refuses a D16 binding in the old format", not Valid);
      Auto_Store.Load (Old, Valid);
      Next := Old;
      Next.Common.Offset := 7;
      Next.Details.Speaks := Family_LR12;
      Next.Details.As_LR12 := (Number => 63);
      Next.Details.As_D16 := (others => <>);
      loop
         EEPROM.Cells := Start;
         EEPROM.Power_Up;
         EEPROM.Fail_After (Left, Torn => 16#02#);
         Auto_Store.Save (Next, Valid);
         exit when not EEPROM.Has_Failed;
         EEPROM.Power_Up;
         Auto_Store.Load (A, Valid);
         Ok := Ok and then Valid and then (A = Old or else A = Next);
         Left := Left + 1;
      end loop;
      Check ("both, bound with D16, then with LR12, power lost during any "
             & "write: one of the two bindings", Ok, Left'Image & " writes");
      EEPROM.Power_Up;
      Auto_Store.Load (A, Valid);
      Check ("both stores LR12 and reads it", Valid and then A = Next);
      LR12_Store.Load (Alone, Valid);
      Check ("both stores LR12, LR12 alone reads",
             Valid and then Alone.Common = Next.Common
             and then Alone.Details.Number = 63);
      D16_Store.Load (D16, Valid);
      Check ("both stores LR12, D16 alone refuses", not Valid);
      Alone.Details.Number := 0;
      LR12_Store.Save (Alone, Valid);
      Auto_Store.Load (A, Valid);
      Check ("LR12 alone stores, both reads",
             Valid and then A.Details.Speaks = Family_LR12
             and then A.Common = Alone.Common
             and then A.Details.As_LR12.Number = 0);
      Auto_Store.Save (Old, Valid);
      LR12_Store.Load (Alone, Valid);
      Check ("both stores D16, LR12 alone refuses", not Valid);
   end Check_LR12;

   procedure Run (All_Ok : out Boolean) is
      procedure Auto_D8 is new Check_Bindings
        ("both, bound with D8", FrSky.Auto.Protocol, Family_D8);
      procedure Auto_D16 is new Check_Bindings
        ("both, bound with D16", FrSky.Auto.Protocol, Family_D16);
      procedure D8_Only is new Check_Bindings
        ("D8 alone", FrSky.D8.Protocol, Family_D8);
      procedure D16_Only is new Check_Bindings
        ("D16 alone", FrSky.D16.Protocol, Family_D16);
      procedure D8_To_Auto is new Check_Exchange
        ("D8 alone stores, both reads",
         FrSky.D8.Protocol, FrSky.Auto.Protocol, Family_D8, True);
      procedure D16_To_Auto is new Check_Exchange
        ("D16 alone stores, both reads",
         FrSky.D16.Protocol, FrSky.Auto.Protocol, Family_D16, True);
      procedure Auto_To_D16 is new Check_Exchange
        ("both stores D16, D16 alone reads",
         FrSky.Auto.Protocol, FrSky.D16.Protocol, Family_D16, True);
      procedure Auto_To_D8 is new Check_Exchange
        ("both stores D16, D8 alone refuses",
         FrSky.Auto.Protocol, FrSky.D8.Protocol, Family_D16, False);
   begin
      Check_Empty;
      Check_Sequence;
      Check_Checksum;
      Check_Power_Loss;
      Check_Damage;
      Check_Wear;
      Check_Formats;
      Check_Steps;
      Auto_D8;
      Auto_D16;
      D8_Only;
      D16_Only;
      Check_Failsafe;
      D8_To_Auto;
      D16_To_Auto;
      Auto_To_D16;
      Auto_To_D8;
      Check_LR12;
      All_Ok := Ok_So_Far;
   end Run;
end Store_Checks;
