--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
package body Mock_ATmega328P
  with SPARK_Mode => Off
is
   use Machine.GPIO;

   type Nanoseconds is range 0 .. 2**62;
   Us    : constant := 1_000;
   Ms    : constant := 1_000_000;
   Never : constant Nanoseconds := Nanoseconds'Last;

   --  Until the program of a chip that has left reset drives its outputs
   Start_Up : constant := 4 * Ms;

   Time : Nanoseconds := 1_000 * Ms;
   Chip : Setting;

   type Memory is array (Natural range <>) of Byte;
   Flash_Memory  : Memory (0 .. 32 * 1024 - 1);
   EEPROM_Memory : Memory (0 .. 1023);
   Page_Buffer   : Memory (0 .. 127);

   Counts     : array (Offence) of Natural := (others => 0);
   Erase_Count, Write_Count, Instructions : Natural := 0;

   --  The lines
   SCK, MOSI   : Level := Low;
   Are_Taken   : Boolean := False;
   Is_Pulled   : Boolean := False;              --  RESET
   Released_At : Nanoseconds := 0;              --  if not Is_Pulled
   Pulled_At   : Nanoseconds := 0;              --  if Is_Pulled
   Last_Edge   : Nanoseconds := 0;

   --  The interface
   Is_In_Step  : Boolean := False;              --  SCK was low at the start
   Is_Enabled  : Boolean := False;
   Received    : array (1 .. 4) of Byte := (others => 0);
   Shift_In    : Byte := 0;
   Shift_Out   : Byte := 16#FF#;
   Bits        : Natural range 0 .. 31 := 0;
   Is_High     : Boolean := False;              --  SCK, as the chip saw it
   Busy_Until  : Nanoseconds := 0;
   Next_Lock   : Byte := 16#FF#;                --  from the next start on

   procedure Blame (Kind : Offence) is
   begin
      Counts (Kind) := Counts (Kind) + 1;
   end Blame;

   function Count (Kind : Offence) return Natural is (Counts (Kind));

   function Offences return Natural is
      Sum : Natural := 0;
   begin
      for Kind in Offence loop
         if Kind /= Edge_Too_Soon then
            Sum := Sum + Counts (Kind);
         end if;
      end loop;
      return Sum;
   end Offences;

   function Erasures return Natural is (Erase_Count);
   function Page_Writes return Natural is (Write_Count);
   function Instructions_Seen return Natural is (Instructions);
   function Flash (Address : Natural) return Byte is (Flash_Memory (Address));
   function EEPROM (Address : Natural) return Byte is
     (EEPROM_Memory (Address));
   function Lock_Bits return Byte is (Chip.Lock_Bits);

   procedure Set_Flash (Address : Natural; Value : Byte) is
   begin
      Flash_Memory (Address) := Value;
   end Set_Flash;

   procedure Insert (Chip : Setting := (others => <>)) is
   begin
      Mock_ATmega328P.Chip := Chip;
      for A in Flash_Memory'Range loop
         Flash_Memory (A) := Byte'Mod (A * 7 + A / 256 + 3);
      end loop;
      for A in EEPROM_Memory'Range loop
         EEPROM_Memory (A) := Byte'Mod (A * 5 + A / 256 + 1);
      end loop;
      Page_Buffer  := (others => 16#FF#);
      Counts       := (others => 0);
      Erase_Count  := 0;
      Write_Count  := 0;
      Instructions := 0;
      Are_Taken    := False;
      Is_Pulled    := False;
      Released_At  := 0;
      Is_Enabled   := False;
      Is_In_Step   := False;
      Busy_Until   := 0;
      Bits         := 0;
      Is_High      := False;
      Next_Lock    := Chip.Lock_Bits;
   end Insert;

   function Is_Reset_High return Boolean is
     (not Chip.Reset_Shorted and then not Is_Pulled
      and then Time - Released_At >= Nanoseconds (Chip.Rise_Us) * Us);

   function Are_Lines_Free return Boolean is
     (not Are_Taken and then not Is_Pulled);

   function CPU_Clocks (N : Nanoseconds) return Nanoseconds is
     (N * 1_000_000_000 / Nanoseconds (Chip.CPU_Hz));

   --  Shortest level of SCK
   function Least_Level return Nanoseconds is
     (CPU_Clocks (if Chip.CPU_Hz >= 12_000_000 then 3 else 2));

   procedure Check_Fight is
   begin
      if Are_Taken and then Chip.Is_There and then Is_Reset_High
        and then Time - Released_At
                 > Start_Up + Nanoseconds (Chip.Rise_Us) * Us
      then
         Blame (Lines_Fighting);
      end if;
   end Check_Fight;

   --  Instructions

   function Address_Low return Natural is (Natural (Received (3)));
   function Word_Address return Natural is
     ((Natural (Received (2)) * 256 + Address_Low) mod 2**14);

   --  What goes out during the fourth byte
   function Answer return Byte is
      Locked : constant Boolean := (Chip.Lock_Bits and 3) = 0;
   begin
      if Time < Busy_Until and then Received (1) /= 16#F0# then
         return 16#A5#;
      end if;
      case Received (1) is
         when 16#F0# => return (if Time < Busy_Until then 16#FF# else 16#FE#);
         when 16#30# =>
            return Chip.Signature (Natural (Received (3) and 3) mod 3);
         when 16#38# => return 16#7B#;
         when 16#50# =>
            return (if Received (2) = 0 then Chip.Low_Fuse
                    else Chip.Extended_Fuse);
         when 16#58# =>
            return (if Received (2) = 0 then Chip.Lock_Bits
                    else Chip.High_Fuse);
         when 16#20# =>
            return (if Locked then Received (3)
                    else Flash_Memory (2 * Word_Address));
         when 16#28# =>
            return (if Locked then Received (3)
                    else Flash_Memory (2 * Word_Address + 1));
         when 16#A0# =>
            return (if Locked then 16#FF#
                    else EEPROM_Memory
                           ((Natural (Received (2)) * 256 + Address_Low)
                            mod 1024));
         when others => return Received (3);
      end case;
   end Answer;

   procedure Work (Duration : Nanoseconds) is
   begin
      Busy_Until := (if Chip.Stays_Busy then Never else Time + Duration);
   end Work;

   procedure Write_Page is
      First : constant Natural := 2 * (Word_Address / 64 * 64);
   begin
      Write_Count := Write_Count + 1;
      if (Chip.Lock_Bits and 1) = 1 then
         for K in Page_Buffer'Range loop
            if Flash_Memory (First + K) /= 16#FF# then
               Blame (Page_Not_Erased);
               exit;
            end if;
         end loop;
         for K in Page_Buffer'Range loop
            Flash_Memory (First + K) :=
              Flash_Memory (First + K) and Page_Buffer (K);
            if First + K = Chip.Bad_Cell then
               Flash_Memory (First + K) := Flash_Memory (First + K) and 16#7F#;
            end if;
         end loop;
      end if;
      Page_Buffer := (others => 16#FF#);
      Work (4_500 * Us);
   end Write_Page;

   procedure Erase_Chip is
   begin
      Erase_Count   := Erase_Count + 1;
      Flash_Memory  := (others => 16#FF#);
      if (Chip.High_Fuse and 8) /= 0 then             --  EESAVE
         EEPROM_Memory := (others => 16#FF#);
      end if;
      if not Chip.Stays_Locked then
         Next_Lock := 16#FF#;
      end if;
      Work (9 * Ms);
   end Erase_Chip;

   procedure Carry_Out is
   begin
      Instructions := Instructions + 1;
      if Time < Busy_Until and then Received (1) /= 16#F0# then
         Blame (Disturbed_While_Busy);
         return;
      end if;
      case Received (1) is
         when 16#AC# =>
            case Received (2) is
               when 16#53# => null;
               when 16#80# => Erase_Chip;
               when 16#E0# | 16#A0# | 16#A8# | 16#A4# =>
                  Blame (Wrote_Fuse_Or_Lock);
               when others => Blame (Unknown_Instruction);
            end case;
         when 16#40# | 16#48# =>
            Page_Buffer (2 * (Address_Low mod 64)
                         + (if Received (1) = 16#48# then 1 else 0)) :=
              Received (4);
         when 16#4C# => Write_Page;
         when 16#C0# .. 16#C2# => Blame (Wrote_EEPROM);
         when 16#F0# | 16#30# | 16#38# | 16#50# | 16#58# | 16#20# | 16#28#
            | 16#A0# => null;
         when others => Blame (Unknown_Instruction);
      end case;
   end Carry_Out;

   --  Edges, as far as the chip sees them

   procedure Take_Bit is
   begin
      Shift_In := Shift_In * 2 + (if MOSI = High then 1 else 0);
      if Bits mod 8 = 7 then
         Received (Bits / 8 + 1) := Shift_In;
      end if;
      if Bits < 31 then
         Bits := Bits + 1;
         return;
      end if;
      Bits := 0;
      if Is_Enabled then
         Carry_Out;
      elsif Is_In_Step and then Received (1) = 16#AC#
        and then Received (2) = 16#53#
      then
         if Time - Pulled_At >= 20 * Ms then
            Is_Enabled := True;
         else
            Blame (Enabled_Too_Soon);
         end if;
      end if;
   end Take_Bit;

   --  Bits has already been counted up.
   procedure Give_Bit is
      Is_Enabling : constant Boolean :=
        Is_In_Step and then Received (1) = 16#AC#
        and then Received (2) = 16#53#
        and then Time - Pulled_At >= 20 * Ms;
   begin
      if Bits mod 8 /= 0 then
         Shift_Out := Shift_Out * 2;
      else
         Shift_Out :=
           (case Bits / 8 is
               when 0 => 0,
               when 1 => (if Is_Enabled and then Chip.Is_Echoing
                          then Received (1) else 0),
               when 2 => (if Is_Enabled then
                            (if Chip.Is_Echoing then Received (2) else 0)
                          elsif Is_Enabling then 16#53# else 16#FF#),
               when others => (if Is_Enabled then Answer else 0));
      end if;
   end Give_Bit;

   function Is_Listening return Boolean is
     (Chip.Is_There and then Is_Pulled and then Are_Taken
      and then (Chip.Lost_After = 0
                or else Instructions < Chip.Lost_After));

   procedure Set_SCK (To : Level) is
      Is_Late_Enough : constant Boolean :=
        Time - Last_Edge > Least_Level;
   begin
      Check_Fight;
      if To = SCK then
         return;
      end if;
      SCK := To;
      Last_Edge := Time;
      if not Is_Listening then
         return;
      elsif not Is_Late_Enough then
         Blame (Edge_Too_Soon);                       --  and not seen
         return;
      end if;
      if To = High and then not Is_High then
         Is_High := True;
         Take_Bit;
         if Chip.Slips_After /= 0 and then Instructions = Chip.Slips_After
           and then Bits = 5
         then
            Take_Bit;
         end if;
      elsif To = Low and then Is_High then
         Is_High := False;
         Give_Bit;
      end if;
   end Set_SCK;

   procedure Set_MOSI (To : Level) is
   begin
      Check_Fight;
      MOSI := To;
   end Set_MOSI;

   function Get_MISO return Level is
     (if Chip.Is_MISO_Tied then MOSI
      elsif not Is_Listening then Chip.Idle_MISO
      elsif (Shift_Out and 16#80#) = 0 then Low
      else High);

   procedure Set_Reset (To : Level) is
      Was_High : constant Boolean := Is_Reset_High;
      Pulse    : constant Nanoseconds := Time - Released_At;
   begin
      Check_Fight;
      if To = High then
         if Is_Pulled then
            Is_Pulled   := False;
            Released_At := Time;
            if Time < Busy_Until and then Busy_Until /= Never then
               Blame (Disturbed_While_Busy);
            end if;
         end if;
      elsif not Is_Pulled then
         Is_Pulled := True;
         Pulled_At := Time;
         --  Only a pulse that lasted for two clocks after it had risen
         --  starts the interface again.
         if Was_High
           and then Pulse - Nanoseconds (Chip.Rise_Us) * Us > CPU_Clocks (2)
           and then Chip.Deaf_Starts > 0
         then
            Chip.Deaf_Starts := Chip.Deaf_Starts - 1;
            Is_Enabled := False;
            Is_In_Step := False;
         elsif Was_High
           and then Pulse - Nanoseconds (Chip.Rise_Us) * Us > CPU_Clocks (2)
         then
            Is_Enabled  := False;
            Is_In_Step  := Are_Taken and then SCK = Low;
            Bits        := 0;
            Is_High     := False;
            Shift_Out   := 16#FF#;
            Page_Buffer := (others => 16#FF#);
            Chip.Lock_Bits := Next_Lock;
         end if;
      end if;
   end Set_Reset;

   function Get_Reset return Level is (if Is_Reset_High then High else Low);

   procedure Take_Lines is
   begin
      Are_Taken := True;
      SCK       := Low;
      MOSI      := Low;
      Last_Edge := Time;
      Check_Fight;
   end Take_Lines;

   procedure Release_Lines is
   begin
      Set_Reset (High);
      Are_Taken := False;
   end Release_Lines;

   procedure Delay_Us (Us : Microseconds) is
   begin
      Time := Time + Nanoseconds (Us) * Mock_ATmega328P.Us;
      Check_Fight;
   end Delay_Us;

   procedure Delay_Ms (Ms : Milliseconds) is
   begin
      Time := Time + Nanoseconds (Ms) * Mock_ATmega328P.Ms;
      Check_Fight;
   end Delay_Ms;

   function Now return Ticks is
   begin
      Time := Time + Us;
      return Ticks'Mod (Time / Us);
   end Now;

end Mock_ATmega328P;
