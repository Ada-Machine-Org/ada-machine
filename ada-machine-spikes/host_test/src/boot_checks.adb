--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with Ada.Numerics.Discrete_Random;
with Ada.Text_IO; use Ada.Text_IO;
with Ada.Containers.Vectors;
with Boot;        use Boot;
with Boot.Loader;
with Machine;

package body Boot_Checks
  with SPARK_Mode => Off     --  exceptions, for a supply that goes
is
   use type Machine.Byte;

   Passed : Boolean;

   procedure Check (Name : String; Ok : Boolean; Detail : String := "") is
   begin
      Put_Line ((if Ok then "PASS  " else "FAIL  ") & "Boot loader: " & Name
                & (if Ok or else Detail = "" then "" else ": " & Detail));
      Passed := Passed and then Ok;
   end Check;

   package Random_Bytes is new Ada.Numerics.Discrete_Random (Byte);
   Dice : Random_Bytes.Generator;
   function Any return Byte is (Random_Bytes.Random (Dice));

   ---------------
   -- The flash --
   ---------------

   type Flash_Contents is array (Address) of Byte;
   Empty : constant Flash_Contents := (others => 16#FF#);
   Flash : Flash_Contents := Empty;

   Supply_Gone  : exception;
   Changes      : Natural := 0;       --  erased or programmed, so many times
   Change_Limit : Natural := Natural'Last;           --  the supply goes then
   No_Address   : constant := -1;
   Bad_Cell     : Integer := No_Address;  --  its bits do not become 0

   --  True if the supply goes during this change: some bits have changed,
   --  others not.
   function Is_Last_Change return Boolean is
   begin
      Changes := Changes + 1;
      return Changes >= Change_Limit;
   end Is_Last_Change;

   procedure Read (From : Address; Value : out Byte) is
   begin
      Value := Flash (From);
   end Read;

   Offences : Natural := 0;            --  written without an erase before it

   procedure Erase_At (First : Address) is
      Last : constant Boolean := Is_Last_Change;
   begin
      for A in First .. First + Page_Bytes - 1 loop
         Flash (A) := Flash (A) or (if Last then Any else 16#FF#);
      end loop;
      if Last then
         raise Supply_Gone;
      end if;
   end Erase_At;

   procedure Write_At (First : Address; Data : Page_Data) is
      Last  : constant Boolean := Is_Last_Change;
      Place : Address;
   begin
      for K in Data'Range loop
         Place := First + Address (K);
         if Flash (Place) /= 16#FF# then
            Offences := Offences + 1;
         end if;
         if Integer (Place) /= Bad_Cell then
            Flash (Place) := Data (K) or (if Last then Any else 0);
         end if;
      end loop;
      if Last then
         raise Supply_Gone;
      end if;
   end Write_At;

   procedure Erase (Page : Program_Page) is
   begin
      Erase_At (Address (Page) * Page_Bytes);
   end Erase;

   procedure Program (Page : Program_Page; Data : Page_Data) is
   begin
      Write_At (Address (Page) * Page_Bytes, Data);
   end Program;

   procedure Erase_Mark is
   begin
      Erase_At (Mark_Start);
   end Erase_Mark;

   procedure Write_Mark is
      Data : Page_Data := (others => 16#FF#);
   begin
      for K in Mark'Range loop
         Data (Page_Offset (K)) := Mark (K);
      end loop;
      Write_At (Mark_Start, Data);
   end Write_Mark;

   --------------
   -- The line --
   --------------

   type Event (What : Arrival := Beat) is record
      case What is
         when A_Byte => Value : Byte;
         when Damage | Beat => null;
      end case;
   end record;
   package Event_Lists is new Ada.Containers.Vectors (Positive, Event);
   package Byte_Lists is new Ada.Containers.Vectors (Positive, Byte);
   use type Byte_Lists.Vector;

   To_Loader   : Event_Lists.Vector;
   From_Loader : Byte_Lists.Vector;
   Position    : Natural := 0;
   Bytes_In_Beat : Natural := 0;
   Beats_Gone    : Natural := 0;
   Beat_Limit    : constant := 5_000;                      --  82 seconds

   procedure Listen (Value : out Byte; What : out Arrival) is
      Next : Event;
   begin
      Value := 16#A5#;                  --  what a beat gives means nothing
      if Bytes_In_Beat = 188 or else Position >= To_Loader.Last_Index then
         Next := (What => Beat);        --  188 bytes last as long as a beat
      else
         Position := Position + 1;
         Next := To_Loader (Position);
      end if;
      What := Next.What;
      case Next.What is
         when A_Byte =>
            Value := Next.Value;
            Bytes_In_Beat := Bytes_In_Beat + 1;
         when Damage =>
            Bytes_In_Beat := Bytes_In_Beat + 1;
         when Beat =>
            Bytes_In_Beat := 0;
            Beats_Gone := Beats_Gone + 1;
            if Beats_Gone > Beat_Limit then
               raise Supply_Gone;                 --  no patience any more
            end if;
      end case;
   end Listen;

   procedure Send (Value : Byte) is
   begin
      From_Loader.Append (Value);
   end Send;

   --  What a start did
   type Ending is (Started, Waits, Without_Supply);
   Was_Runnable : Boolean;
   Result       : Ending;

   procedure Power_Up (Until_Change : Natural := Natural'Last) is
      --  Here, so that all of its variables are as after a reset
      package Loader is new Boot.Loader
        (Listen, Send, Read, Erase, Program, Erase_Mark, Write_Mark);
      Runnable : Boolean;
   begin
      From_Loader.Clear;
      Position := 0;
      Bytes_In_Beat := 0;
      Beats_Gone := 0;
      Changes := 0;
      Change_Limit := Until_Change;
      Loader.Look (Runnable);
      Was_Runnable := Runnable;
      Loader.Run (Runnable);
      Result := Started;
   exception
      when Supply_Gone =>
         Result := (if Beats_Gone > Beat_Limit then Waits else Without_Supply);
   end Power_Up;

   --------------
   -- Programs --
   --------------

   type Image is record
      Pages    : Page_Number;
      Contents : Flash_Contents;
   end record;

   --  A step of the checksum backwards
   procedure Take_Out (Value : Byte; From : in out Checksum) is
   begin
      for Bit in 1 .. 8 loop
         From := (if From mod 2 = 1
                  then (From xor 16#1021#) / 2 + 16#8000# else From / 2);
      end loop;
      From := From xor Checksum (Value) * 256;
   end Take_Out;

   --  At_Count: how many pages it says that it has
   function New_Program (Pages : Page_Number; At_Count : Byte) return Image is
      P    : Image := (Pages, Empty);
      Last : constant Address := Address (Pages) * Page_Bytes - 1;
      Before : Checksum := Checksum_Start;
      After  : Checksum := Checksum_Good;
   begin
      for A in 0 .. Last loop
         P.Contents (A) := Any;
      end loop;
      P.Contents (16#64#) := At_Count;
      P.Contents (16#65#) := 0;
      for A in Address range 0 .. 16#65# loop
         Add (P.Contents (A), Before);
      end loop;
      for A in reverse Address range 16#68# .. Last loop
         Take_Out (P.Contents (A), After);
      end loop;
      Take_Out (0, After);
      Take_Out (0, After);
      Before := Before xor After;
      P.Contents (16#66#) := Byte (Before / 256);
      P.Contents (16#67#) := Byte (Before mod 256);
      return P;
   end New_Program;

   function New_Program (Pages : Page_Number) return Image is
     (New_Program (Pages, Byte (Pages)));

   ---------------
   -- The tools --
   ---------------

   type Byte_List is array (Positive range <>) of Byte;
   type Offset_List is array (Positive range <>) of Integer;
   Expected : Byte_Lists.Vector;

   procedure Say (Data : Byte_List) is
   begin
      for B of Data loop
         To_Loader.Append ((A_Byte, B));
      end loop;
   end Say;

   procedure Pause (Beats : Natural) is
   begin
      for K in 1 .. Beats loop
         To_Loader.Append ((What => Beat));
      end loop;
   end Pause;

   No_Bytes : constant Byte_List (1 .. 0) := (others => 0);

   --  A command and the answer that it should get
   procedure Ask (Command : Byte_List; Data : Byte_List := No_Bytes;
                  Good : Boolean := True) is
   begin
      Say (Command & 16#20#);
      Expected.Append (16#14#);
      for B of Data loop
         Expected.Append (B);
      end loop;
      Expected.Append (if Good then 16#10# else 16#11#);
   end Ask;

   function Letter (C : Character) return Byte is (Character'Pos (C));

   procedure Forget_Line is
   begin
      To_Loader.Clear;
      Expected.Clear;
   end Forget_Line;

   procedure Ask_Address (At_Address : Address) is
      Word : constant Address := At_Address / 2;
   begin
      Ask ((Letter ('U'), Byte (Word mod 256), Byte (Word / 256)));
   end Ask_Address;

   function Page_Of (P : Image; Page : Page_Number) return Byte_List is
      Result : Byte_List (1 .. Page_Bytes);
   begin
      for K in Result'Range loop
         Result (K) :=
           P.Contents (Address (Page) * Page_Bytes + Address (K - 1));
      end loop;
      return Result;
   end Page_Of;

   procedure Ask_Write (Page : Page_Number; Data : Byte_List;
                        Good : Boolean := True) is
   begin
      Ask_Address (Address (Page) * Page_Bytes);
      Ask (Byte_List'(Letter ('d'), 0, Data'Length, Letter ('F')) & Data,
           Good => Good);
   end Ask_Write;

   procedure Ask_Read (Page : Page_Number; Data : Byte_List) is
   begin
      Ask_Address (Address (Page) * Page_Bytes);
      Ask ((Letter ('t'), 0, Data'Length, Letter ('F')), Data);
   end Ask_Read;

   Sync        : constant Byte_List := (1 => 16#30#);
   Enter       : constant Byte_List := (1 => 16#50#);
   Leave       : constant Byte_List := (1 => 16#51#);
   Who         : constant Byte_List := (1 => 16#75#);
   ATmega328P  : constant Byte_List := (16#1E#, 16#95#, 16#0F#);

   --  As the programmer of the web IDE does it: first a page 0 with which
   --  the chip stays where it is, and the right one last.
   procedure Upload (P : Image; Finish : Boolean := True) is
      Stay : Byte_List (1 .. Page_Bytes) := (others => 16#FF#);
   begin
      Stay (1) := 16#FF#;
      Stay (2) := 16#CF#;                                  --  RJMP to itself
      Ask (Sync);
      Pause (3);
      Ask (Who, ATmega328P);
      Ask (Enter);
      Ask_Write (0, Stay);
      for Page in 1 .. P.Pages - 1 loop
         Ask_Write (Page, Page_Of (P, Page));
      end loop;
      Ask_Read (0, Stay);
      for Page in 1 .. P.Pages - 1 loop
         Ask_Read (Page, Page_Of (P, Page));
      end loop;
      Ask_Write (0, Page_Of (P, 0));
      Ask_Read (0, Page_Of (P, 0));
      if Finish then
         Ask (Leave);
      end if;
   end Upload;

   --  As avrdude does it: one page after the other from 0 on
   procedure Upload_Like_Avrdude (P : Image) is
   begin
      Say ((16#30#, 16#20#));
      Pause (15);
      Say ((16#30#, 16#20#));
      Pause (15);
      Expected.Append (16#14#);
      Expected.Append (16#10#);
      Expected.Append (16#14#);
      Expected.Append (16#10#);
      Ask (Sync);
      Ask ((16#41#, 16#81#), (1 => 1));
      Ask ((16#41#, 16#82#), (1 => 1));
      Ask ((16#42#, 16#86#, 0, 0, 1, 1, 1, 1, 3, 255, 255, 255, 255, 0, 128,
            4, 0, 0, 0, 128, 0));
      Ask ((16#45#, 4, 16#D7#, 16#C2#, 0));
      Ask (Enter);
      Ask (Who, ATmega328P);
      Ask ((16#56#, 16#AC#, 16#80#, 0, 0), (1 => 0));     --  erase the chip
      for Page in 0 .. P.Pages - 1 loop
         Ask_Write (Page, Page_Of (P, Page));
      end loop;
      for Page in 0 .. P.Pages - 1 loop
         Ask_Read (Page, Page_Of (P, Page));
      end loop;
      Ask (Leave);
   end Upload_Like_Avrdude;

   function State return String is
     (Result'Image & ", beats" & Beats_Gone'Image & ", changes" & Changes'Image
      & ", answers" & From_Loader.Length'Image & " of"
      & Expected.Length'Image);

   function Is_Empty (From, To : Address) return Boolean is
     (for all A in From .. To => Flash (A) = 16#FF#);

   --  Does the flash hold this program? What a longer one before it has left
   --  behind it does not matter.
   function Holds (P : Image) return Boolean is
     (for all A in 0 .. Address (P.Pages) * Page_Bytes - 1 =>
        Flash (A) = P.Contents (A));

   --  Some bytes that stand for the loader, to see that they stay
   procedure Put_Loader is
   begin
      for A in Address range Loader_Start .. Address'Last loop
         Flash (A) := Byte (A mod 251);
      end loop;
   end Put_Loader;

   function Loader_Is_There return Boolean is
     (for all A in Address range Loader_Start .. Address'Last =>
        Flash (A) = Byte (A mod 251));

   Old_One, New_One, Longest : Image;

   procedure Insert (P : Image) is
   begin
      Flash := P.Contents;
      for K in Mark'Range loop
         Flash (Mark_Start + Address (K)) := Mark (K);
      end loop;
      Put_Loader;
   end Insert;

   function Has_Mark return Boolean is
     (for all K in Mark'Range =>
        Flash (Mark_Start + Address (K)) = Mark (K));

   ------------
   -- Checks --
   ------------

   procedure Check_Starts is
   begin
      for Power_On in Boolean loop
         for Watchdog in Boolean loop
            Check ("jumper only after power-on alone, " & Power_On'Image & " "
                   & Watchdog'Image,
                   May_Look_For_Jumper ((Power_On, Watchdog))
                   = (Power_On and not Watchdog));
         end loop;
      end loop;

      Forget_Line;
      Insert (Old_One);
      Power_Up;
      Check ("nobody there, with a program: 3 seconds",
             Was_Runnable and then Result = Started and then Beats_Gone = 184
             and then Changes = 0 and then From_Loader.Is_Empty, State);

      Flash := Empty;
      Put_Loader;
      Power_Up;
      Check ("nobody there, no program: waits for ever",
             not Was_Runnable and then Result = Waits and then Changes = 0
             and then From_Loader.Is_Empty, State);

      --  A program that is there comes back after a session that only looks.
      Insert (Old_One);
      Ask (Sync);
      Ask (Enter);
      Ask_Read (1, Page_Of (Old_One, 1));
      Ask_Read (0, Page_Of (Old_One, 0));
      Ask (Leave);
      Power_Up;
      Check ("a session that only reads, then the program starts at once",
             Result = Started and then Beats_Gone < 2 and then Changes = 0
             and then From_Loader = Expected and then Holds (Old_One), State);
   end Check_Starts;

   procedure Check_Uploads is
      procedure Try (Name : String; P : Image) is
      begin
         Power_Up;
         Check (Name, Result = Started and then From_Loader = Expected
                and then Holds (P) and then Has_Mark
                and then Loader_Is_There, State);
      end Try;
   begin
      Forget_Line;
      Upload (New_One);
      Insert (Old_One);
      Try ("upload over another program", New_One);
      Flash := Empty;
      Put_Loader;
      Try ("upload into an empty chip", New_One);
      Check ("nothing behind the program is touched",
             Is_Empty (Address (New_One.Pages) * Page_Bytes,
                       Mark_Start - 1));
      Try ("the same program again", New_One);

      Forget_Line;
      Upload_Like_Avrdude (New_One);
      Insert (Old_One);
      Try ("upload as avrdude does it", New_One);

      Forget_Line;
      Upload (Longest);
      Insert (Old_One);
      Try ("the longest program there can be", Longest);

      --  A tool that has begun and thinks for 2.9 s, again and again
      Forget_Line;
      Insert (Old_One);
      Ask (Sync);
      Ask (Enter);
      for K in 1 .. 5 loop
         Pause (180);
         Ask (Who, ATmega328P);
      end loop;
      Ask (Leave);
      Try ("a slow tool", Old_One);

      --  The tool is started first, and asks every 2 seconds.
      Forget_Line;
      Insert (Old_One);
      Pause (122);
      Upload (New_One);
      Try ("a tool that comes 2 seconds late", New_One);
   end Check_Uploads;

   --  The supply goes during any of the changes.
   procedure Check_Without_Supply is
      Whole, Half, Unlucky, Not_Again : Natural := 0;
      Count : Natural;
   begin
      for Like_Avrdude in Boolean loop
         for Had_Program in Boolean loop
            Forget_Line;
            if Like_Avrdude then
               Upload_Like_Avrdude (New_One);
            else
               Upload (New_One);
            end if;
            Insert (Old_One);
            Power_Up;
            Count := Changes;
            for Last in 1 .. Count loop
               for Try in 1 .. 20 loop
                  if Had_Program then
                     Insert (Old_One);
                  else
                     Flash := Empty;
                     Put_Loader;
                  end if;
                  Forget_Line;
                  if Like_Avrdude then
                     Upload_Like_Avrdude (New_One);
                  else
                     Upload (New_One);
                  end if;
                  Power_Up (Until_Change => Last);
                  Forget_Line;
                  Power_Up;
                  if not Was_Runnable then
                     Half := Half + 1;
                     Not_Again := Not_Again + Boolean'Pos (Result /= Waits);
                  elsif Holds (New_One) or else Holds (Old_One) then
                     Whole := Whole + 1;
                  else
                     Unlucky := Unlucky + 1;
                  end if;
                  if Try = 1 then
                     Upload (New_One);
                     Power_Up;
                     if Result /= Started or else not Holds (New_One)
                       or else not Loader_Is_There
                     then
                        Not_Again := Not_Again + 1;
                     end if;
                  end if;
               end loop;
            end loop;
         end loop;
      end loop;
      Check ("supply gone during any change: never starts half a program",
             Unlucky = 0 and then Half > 100, Unlucky'Image & Half'Image);
      Check ("after that it waits, and takes an upload", Not_Again = 0,
             Not_Again'Image);
   end Check_Without_Supply;

   --  The line is cut after any byte.
   procedure Check_Cut_Line is
      Whole : Event_Lists.Vector;
      Bad   : Natural := 0;
      First_Write : Natural := 0;
   begin
      Forget_Line;
      Upload (New_One);
      Whole := To_Loader;
      for Length in 1 .. Whole.Last_Index loop
         Insert (Old_One);
         To_Loader.Clear;
         for K in 1 .. Length loop
            To_Loader.Append (Whole (K));
         end loop;
         Power_Up;
         if Changes = 0 then
            First_Write := Length;
            Bad := Bad + Boolean'Pos (Result /= Started
                                      or else not Holds (Old_One));
         elsif Length < Whole.Last_Index then
            Bad := Bad + Boolean'Pos (Result /= Waits);
         else
            Bad := Bad + Boolean'Pos (Result /= Started
                                      or else not Holds (New_One));
         end if;
      end loop;
      Check ("line cut after any byte: the old program, or none, or the new "
             & "one", Bad = 0 and then First_Write in 100 .. 200, Bad'Image);
   end Check_Cut_Line;

   procedure Check_Noise is
      Limit : constant := 184 + 17;

      procedure Try (Name : String; Answers : Boolean := False) is
      begin
         Insert (Old_One);
         Power_Up;
         Check (Name, Result = Started and then Changes = 0
                and then Beats_Gone in 184 .. Limit
                and then (Answers or else From_Loader.Is_Empty)
                and then Holds (Old_One), State);
         Flash := Empty;
         Put_Loader;
         Power_Up;
         Check (Name & ", without a program", Result = Waits
                and then Changes = 0, State);
      end Try;
   begin
      for Round in 1 .. 10 loop
         Forget_Line;
         for K in 1 .. 50_000 loop
            To_Loader.Append ((A_Byte, Any));
         end loop;
         Try ("random bytes without a break" & Round'Image, Answers => True);
      end loop;

      Forget_Line;
      for K in 1 .. 50_000 loop
         To_Loader.Append
           (if Any < 200 then (What => Damage) else (A_Byte, Any));
      end loop;
      Try ("noise with framing errors");

      Forget_Line;
      for K in 1 .. 50_000 loop
         To_Loader.Append ((What => Damage));
      end loop;
      Try ("line low all the time");

      --  FrSky's sensor hub: frames of 16#5E#, number, two bytes, 16#5E#.
      --  0 is among the numbers, and 16#30# among the values.
      Forget_Line;
      for K in 1 .. 2_000 loop
         Say ((16#5E#, 16#30#, 16#20#, 16#50#, 16#5E#, 16#10#,
               Byte (K mod 256), 0, 16#5E#));
         Pause (1);
      end loop;
      Try ("a sensor's data, with a chance synchronisation",
           Answers => True);

      Forget_Line;
      for K in 1 .. 20_000 loop
         Say (Sync & 16#20#);
      end loop;
      Try ("synchronisations without end", Answers => True);

      Forget_Line;
      Say (Sync & 16#20#);
      for K in 1 .. 2_000 loop
         Pause (1);
         Say (Who & 16#20#);
      end loop;
      Try ("questions without end, but no session", Answers => True);

      Forget_Line;
      Ask (Sync);
      To_Loader.Append ((A_Byte, Sync (1)));
      To_Loader.Append ((What => Damage));
      To_Loader.Append ((A_Byte, 16#20#));
      Ask (Sync);
      Say (Who);
      To_Loader.Append ((What => Damage));
      Say ((16#20#, 16#20#));
      Insert (Old_One);
      Power_Up;
      Check ("deaf after a damaged byte", Changes = 0
             and then From_Loader = Expected and then Holds (Old_One), State);

      --  One wrong byte, and everything after it is for nobody.
      Forget_Line;
      Ask (Sync);
      Ask (Enter);
      Say ((16#99#, 16#20#));
      Say (Enter & 16#20#);
      Say (Who & 16#20#);
      Say (Byte_List'(Letter ('d'), 0, 128, Letter ('F'))
           & Page_Of (New_One, 0) & 16#20#);
      Insert (Old_One);
      Power_Up;
      Check ("deaf after an unknown command", Changes = 0
             and then From_Loader = Expected and then Holds (Old_One), State);

      Forget_Line;
      Ask (Sync);
      Ask (Enter);
      Say (Byte_List'(Letter ('d'), 0, 128, Letter ('F'))
           & Page_Of (New_One, 0) & 16#21#);
      Say (Who & 16#20#);
      Insert (Old_One);
      Power_Up;
      Check ("a page with a wrong end mark", Changes = 0
             and then From_Loader = Expected and then Holds (Old_One), State);

      Forget_Line;
      Ask (Sync);
      Ask (Enter);
      Say ((Letter ('d'), 0, 128, Letter ('F')));
      Pause (17);
      Say (Page_Of (New_One, 1) & 16#20#);
      Insert (Old_One);
      Power_Up;
      Check ("a page with a pause in it", Changes = 0
             and then From_Loader = Expected and then Holds (Old_One), State);
   end Check_Noise;

   procedure Check_Commands is
      Data : constant Byte_List := Page_Of (New_One, 0);
      Head : constant Byte_List := (Letter ('d'), 0, 128, Letter ('F'));

      --  Nothing changes, and the answers are as expected.
      procedure Try (Name : String) is
      begin
         Insert (Old_One);
         Power_Up;
         Check (Name, Changes = 0 and then From_Loader = Expected
                and then Result = Started and then Holds (Old_One)
                and then Loader_Is_There, State);
      end Try;
   begin
      Forget_Line;
      Ask (Sync);
      Ask (Head & Data, Good => False);
      Try ("no writing before the session is open");

      Forget_Line;
      Say (Enter & 16#20#);
      Say (Head & Data & 16#20#);
      Try ("no session without synchronisation");

      for Page in Page_Number range 239 .. 255 loop
         Forget_Line;
         Ask (Sync);
         Ask (Enter);
         Ask_Write (Page, Data, Good => False);
         Try ("no writing to the mark or the loader, page" & Page'Image);
      end loop;

      Forget_Line;
      Ask (Sync);
      Ask (Enter);
      Ask_Address (0);
      for High in Byte range 16#40# .. 16#FF# loop
         Ask ((Letter ('U'), 0, High), Good => False);
      end loop;
      Try ("no address behind the flash");

      Forget_Line;
      Ask (Sync);
      Ask (Enter);
      for A in Address range 1 .. 63 loop
         Ask_Address (A * 2);
         Ask (Head & Data, Good => False);
      end loop;
      Try ("no writing across pages");

      Forget_Line;
      Ask (Sync);
      Ask (Enter);
      Ask_Address (0);
      Ask (Byte_List'(Letter ('d'), 0, 128, Letter ('E')) & Data,
           Good => False);
      Ask ((Letter ('t'), 0, 128, Letter ('E')), Good => False);
      Ask ((Letter ('t'), 1, 0, Letter ('F')), Good => False);
      Try ("no EEPROM");

      Forget_Line;
      Ask (Sync);
      Ask (Enter);
      Ask ((16#56#, 16#AC#, 16#A0#, 0, 16#62#), (1 => 0));      --  low fuse
      Ask ((16#56#, 16#AC#, 16#A8#, 0, 16#DE#), (1 => 0));      --  high fuse
      Ask ((16#56#, 16#AC#, 16#E0#, 0, 16#C0#), (1 => 0));      --  lock bits
      Ask ((16#56#, 16#AC#, 16#80#, 0, 0), (1 => 0));           --  erase all
      Try ("commands for the chip do nothing");

      for Letter in Byte loop
         if Letter not in 16#30# | 16#41# | 16#42# | 16#45# | 16#50# | 16#51#
                        | 16#55# | 16#56# | 16#64# | 16#74# | 16#75#
         then
            Forget_Line;
            Ask (Sync);
            Ask (Enter);
            Say ((Letter, 16#20#));
            Insert (Old_One);
            Power_Up;
            if Changes /= 0 or else From_Loader /= Expected
              or else Result /= Started
            then
               Check ("unknown command" & Letter'Image, False, State);
            end if;
         end if;
      end loop;
      Check ("unknown commands get no answer", True);

      Forget_Line;
      Ask (Sync);
      Ask (Enter);
      Ask_Address (Address'Last - 1);
      Ask ((Letter ('t'), 0, 2, Letter ('F')),
           (Byte ((Address'Last - 1) mod 251), Byte (Address'Last mod 251)));
      Try ("reads the flash up to its last byte");
   end Check_Commands;

   procedure Check_Completeness is
      procedure Try (Name : String; P : Image; Good : Boolean := False) is
      begin
         Forget_Line;
         Upload (P, Finish => False);
         Ask (Leave, Good => Good);
         Insert (Old_One);
         Power_Up;
         Check (Name, From_Loader = Expected
                and then Result = (if Good then Started else Waits)
                and then Has_Mark = Good, State);
      end Try;
      P   : Image;
      Bad : Natural := 0;
   begin
      Try ("a program with its mark", New_One, Good => True);
      for Bit in 0 .. 7 loop
         for Page in 0 .. New_One.Pages - 1 loop
            P := New_One;
            declare
               A : constant Address := Address (Page) * Page_Bytes + 2
                 + Address (Any mod 98);
            begin
               P.Contents (A) := P.Contents (A) xor Byte (2 ** Bit);
            end;
            Forget_Line;
            Upload (P);
            Insert (Old_One);
            Power_Up;
            Bad := Bad + Boolean'Pos (Result /= Waits);
         end loop;
      end loop;
      Check ("one wrong bit in any page is found", Bad = 0, Bad'Image);

      for Count of Byte_List'(0, 1, Byte (New_One.Pages) - 1,
                              Byte (New_One.Pages) + 1, 239, 240, 255)
      loop
         P := New_One;
         P.Contents (16#64#) := Count;
         Try ("a program that says" & Count'Image & " pages", P);
         --  Its checksum over all pages is right.
         Try ("a program that says" & Count'Image & " pages, and means it",
              New_Program (New_One.Pages, Count));
      end loop;

      --  Only some pages, and then the end, as avrdude does after an error.
      Forget_Line;
      Ask (Sync);
      Ask (Enter);
      Ask_Write (0, Page_Of (New_One, 0));
      Ask_Write (1, Page_Of (New_One, 1));
      Ask (Leave, Good => False);
      Ask (Sync);
      Ask (Leave, Good => False);
      Upload (New_One);
      Insert (Old_One);
      Power_Up;
      Check ("half an upload, its end refused, then all of it",
             Result = Started and then From_Loader = Expected
             and then Holds (New_One), State);

      --  A cell that keeps its bits, in the program or in the mark
      for Cell of Offset_List'(0, 70, 300, Mark_Start, Mark_Start + 7) loop
         Bad_Cell := Cell;
         Forget_Line;
         if Cell < Mark_Start then
            --  The tool may not have looked.
            Ask (Sync);
            Ask (Enter);
            for Page in 0 .. New_One.Pages - 1 loop
               Ask_Write (Page, Page_Of (New_One, Page));
            end loop;
         else
            Upload (New_One, Finish => False);
         end if;
         Ask (Leave, Good => False);
         Flash := Empty;
         Power_Up;
         Check ("a flash cell that does not hold, at" & Cell'Image,
                Result = Waits and then From_Loader = Expected
                and then not Has_Mark, State);
      end loop;
      Bad_Cell := No_Address;
   end Check_Completeness;

   procedure Run (All_Ok : out Boolean) is
   begin
      Passed := True;
      Random_Bytes.Reset (Dice, 801);
      Old_One := New_Program (7);
      New_One := New_Program (5);
      Longest := New_Program (239);
      Check_Starts;
      Check_Uploads;
      Check_Without_Supply;
      Check_Cut_Line;
      Check_Noise;
      Check_Commands;
      Check_Completeness;
      Check ("no page written without an erase before", Offences = 0,
             Offences'Image);
      All_Ok := Passed;
   end Run;
end Boot_Checks;
