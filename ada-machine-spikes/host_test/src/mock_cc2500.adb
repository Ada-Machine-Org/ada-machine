--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
package body Mock_CC2500
  with SPARK_Mode => Off     --  plain test double
is
   use Machine.GPIO;

   Us     : constant Nanoseconds := 1_000;
   Pin_Ns : constant := 250;                  --  one access by the MCU
   Now_Ns : constant := 3_000;                --  reading its timer

   type Registers is array (Byte range 0 .. 16#2E#) of Byte;

   --  The datasheet's fields, put together register by register
   Reset_State : constant Registers :=
     (0 => 41, 1 => 46, 2 => 63, 3 => 7, 4 => 211, 5 => 145, 6 => 255,
      7 => 4, 8 => 2 ** 6 + 2 ** 2 + 1, 9 | 10 => 0, 11 => 15, 12 => 0,
      13 => 1 * 2 ** 6 + 30, 14 => 196, 15 => 236,
      16 => 2 * 2 ** 6 + 12, 17 => 34, 18 => 2, 19 => 2 * 2 ** 4 + 2,
      20 => 248, 21 => 4 * 2 ** 4 + 7, 22 => 7, 23 => 3 * 2 ** 4,
      24 => 1 * 2 ** 2, 25 => 2 ** 5 + 2 * 2 ** 3 + 2 ** 2 + 2,
      26 => 1 * 2 ** 6 + 2 * 2 ** 4 + 2 ** 3 + 2 ** 2, 27 => 3,
      28 => 2 ** 6, 29 => 2 * 2 ** 6 + 2 ** 4 + 1, 30 => 135, 31 => 107,
      32 => 2 ** 7 + 7 * 2 ** 4 + 2 ** 3,
      33 => 2 ** 6 + 2 ** 4 + 2 ** 2 + 2, 34 => 2 ** 4,
      35 => 2 * 2 ** 6 + 2 * 2 ** 4 + 9, 36 => 10, 37 => 32, 38 => 13,
      39 => 65, 40 => 0, 41 => 89, 42 => 127, 43 => 63, 44 => 136,
      45 => 49, 46 => 2 * 2 ** 2 + 2 + 1);

   IOCFG0 : constant := 2;   CHANNR : constant := 10;
   MCSM1  : constant := 23;  MCSM0  : constant := 24;
   FSCAL1 : constant := 37;

   type Radio_State is (Idle, Calibrating, Settling, Receiving, Stopped);

   Chip  : Options;
   Clock : Nanoseconds := 0;

   Regs  : Registers := Reset_State;
   Table : array (Byte range 0 .. 7) of Byte := (others => 0);
   Fill  : Natural := 0;
   State : Radio_State := Idle;
   Until_Time : Nanoseconds := 0;             --  the end of this state
   Then_RX    : Boolean := False;             --  after the calibration
   Ready_At   : Nanoseconds := 0;             --  the crystal
   Will_Stop  : Boolean := False;             --  when CSN rises

   Selected   : Boolean := False;
   SCK        : Level := Low;
   MOSI       : Level := Low;
   Bits       : Natural := 0;                 --  of this byte
   Bytes      : Natural := 0;                 --  of this transaction
   Shift_In, Shift_Out, Header : Byte := 0;

   SO_Pull, Int_Held : Boolean := False;
   Held_At    : Nanoseconds := 0;
   SO_Line, GDO0_Line : Level := Low;         --  what the wire remembers
   N_Bits, N_Status, N_Receptions, N_Version, N_Selections : Natural := 0;
   Seed       : Nanoseconds := 1;
   N_Transmit, N_Offences : Natural := 0;

   function Time return Nanoseconds is (Clock);
   function Transmissions return Natural is (N_Transmit);
   function Offences return Natural is
     (N_Offences + (if Int_Held then 1 else 0));
   function Is_Asleep return Boolean is
     (State = Stopped and then not Selected);

   procedure Offend is
   begin
      N_Offences := N_Offences + 1;
   end Offend;

   function Random (Below : Nanoseconds) return Nanoseconds is
   begin
      Seed := (Seed * 48_271) mod 2_147_483_647;
      return (Seed / 16) mod Below;
   end Random;

   Start_Time : constant Nanoseconds := 150 * Us;

   function Is_Ready return Boolean is
     (Chip.Crystal_Starts and then Clock >= Ready_At
      and then (State /= Stopped or else Selected));

   procedure Settle is                        --  what time has done
   begin
      while State in Calibrating | Settling and then Clock >= Until_Time loop
         if State = Calibrating then
            Regs (FSCAL1) :=
              (if Chip.Locks and then (Chip.Locks_Above = 0
                                       or else Regs (CHANNR)
                                               <= Chip.Locks_Above)
               then 40 - Regs (CHANNR) / 8 else 16#3F#);
            State := (if Then_RX then Settling else Idle);
            Until_Time := Until_Time + 89 * Us;
         elsif Chip.Receives then
            N_Receptions := N_Receptions + 1;
            State := (if Chip.Packet_Every > 0
                        and then N_Receptions mod Chip.Packet_Every = 0
                      then Idle else Receiving);
         else
            State := Idle;
         end if;
      end loop;
   end Settle;

   procedure Advance (By : Nanoseconds) is
   begin
      Clock := Clock + By;
      Settle;
   end Advance;

   function Now return Ticks is
   begin
      Advance (Now_Ns);
      return Ticks'Mod (Clock / 500);
   end Now;

   procedure Delay_Us (Us : Machine.Microseconds) is
   begin
      Advance (Nanoseconds (Us) * 1_000);
   end Delay_Us;

   procedure Delay_Ms (Ms : Machine.Milliseconds) is
   begin
      Advance (Nanoseconds (Ms) * 1_000_000);
   end Delay_Ms;

   procedure Reset is
   begin
      Regs := Reset_State;
      if Chip.Bad_Register in Regs'Range then
         Regs (Chip.Bad_Register) := Regs (Chip.Bad_Register) xor 4;
      end if;
      Fill := 0;
      State := Idle;
      Will_Stop := False;
      Ready_At := Clock + Start_Time;
   end Reset;

   procedure Insert (Chip : Options) is
   begin
      Mock_CC2500.Chip := Chip;
      Reset;
      Table := (others => 0);
      Selected := False;
      SCK := Low;
      SO_Pull := False;
      Int_Held := False;
      SO_Line := Low;
      GDO0_Line := Low;
      N_Bits := 0;
      N_Status := 0;
      N_Version := 0;
      N_Selections := 0;
      N_Receptions := 0;
      N_Transmit := 0;
      N_Offences := 0;
   end Insert;

   function Status_Byte (Reads : Boolean) return Byte is
     (((if Is_Ready then 0 else 128)
      + 16 * (case State is
                 when Idle | Stopped => 0,
                 when Receiving      => 1,
                 when Calibrating    => 4,
                 when Settling       => 5)
      + (if Reads then 0 else Byte (Natural'Min (15, 64 - Fill))))
      xor (if Chip.Bad_Status_Every > 0
             and then N_Selections mod Chip.Bad_Status_Every = 0
           then 16#04# else 0));

   procedure Strobe (S : Byte) is
   begin
      case S is
         when 16#30# => Reset;
         when 16#31# | 16#35# | 16#38# =>
            N_Transmit := N_Transmit + 1;
         when 16#32# | 16#39# =>              --  only from the idle state
            Will_Stop := State = Idle;
         when 16#33# =>
            if State = Idle then
               State := Calibrating;
               Then_RX := False;
               Until_Time := Clock + 721 * Us;
            end if;
         when 16#34# =>
            if State = Idle then
               Then_RX := True;
               if (Regs (MCSM0) and 16#30#) = 16#10# then
                  State := Calibrating;
                  Until_Time := Clock + 721 * Us;
               else
                  State := Settling;
                  Until_Time := Clock + 89 * Us;
               end if;
            end if;
         when 16#36# => State := Idle;
         when 16#3B# =>
            if Chip.Flushes then
               Fill := 0;
            end if;
         when others => null;
      end case;
   end Strobe;

   function Strength return Byte is
      Channel : constant Byte := Regs (CHANNR);
      Code    : Integer;
   begin
      case Chip.Strength is
         when Same_Everywhere => return 196;
         when Bottom => return Byte (128 + Random (20));
         when Top    => return Byte (100 + Random (20));
         when Normal =>
            Code := -62 + Integer (Random (14));           --  -103 .. -96
            if Channel in 60 .. 125 and then Random (10) = 0 then
               Code := -10;                                --  a WiFi: -77
            end if;
            return Byte (Code + 256);
      end case;
   end Strength;

   --  Counts the readings of VERSION.
   function Version_Now return Byte is
   begin
      N_Version := N_Version + 1;
      return (if Chip.Bad_Version_Every > 0
                and then N_Version mod Chip.Bad_Version_Every = 0
              then Chip.Version xor 16#04# else Chip.Version);
   end Version_Now;

   function Status_Register (A : Byte) return Byte is
      Value : Byte :=
        (case A is
            when 16#30# => Chip.Part,
            when 16#31# => Version_Now,
            when 16#34# => (if State = Receiving then Strength else 128),
            when 16#35# => (case State is
                               when Idle | Stopped => 1,
                               when Calibrating    => 5,
                               when Settling       => 10,
                               when Receiving      => 13),
            when 16#39# => 16#94#,
            when 16#3A# => Byte
              (if Chip.Has_FIFO_Fault and then Fill > 0
               then Fill - 1 else Fill),
            when others => 0);
   begin
      N_Status := N_Status + 1;
      if A > 16#31# and then Chip.Tear_Every > 0
        and then N_Status mod Chip.Tear_Every = 0
      then
         Value := Value xor 16#13#;
      end if;
      return Value;
   end Status_Register;

   --  A whole byte is in Shift_In. Prepares the answer to the next one.
   procedure Take_Byte is
      Address : Byte;
      Reads, Burst : Boolean;

      function Seen (A : Byte) return Byte is
        (if Chip.Address_Bit_Lost then A and 16#FE# else A);
   begin
      Bytes := Bytes + 1;
      if Bytes = 1 then
         Header := Shift_In;
      end if;
      Address := Header and 16#3F#;
      Reads := (Header and 16#80#) /= 0;
      Burst := (Header and 16#40#) /= 0;
      Shift_Out := Status_Byte (Reads);

      if Address in 16#30# .. 16#3D# then
         if Bytes = 1 and then not (Reads and Burst) then
            Strobe (Address);
         elsif Bytes = 1 then
            Shift_Out := Status_Register (Address);
         end if;
         return;
      end if;

      --  The data byte Bytes - 1 has just come in; Bytes goes out next.
      if not Reads and then Bytes >= 2 and then (Burst or else Bytes = 2) then
         if Address = 16#3F# then
            Fill := Natural'Min (64, Fill + 1);
         elsif Address = 16#3E# then
            Table (Byte (Bytes - 2) mod 8) := Shift_In;
         elsif Address + Byte (Bytes - 2) in Regs'Range then
            declare
               To : constant Byte := Address + Byte (Bytes - 2);
            begin
               if To = MCSM1 then
                  N_Transmit := N_Transmit + 1;
               end if;
               Regs (Seen (To)) := Shift_In;
            end;
         end if;
      elsif Reads and then (Burst or else Bytes = 1) then
         if Address = 16#3F# then
            Shift_Out := 0;
         elsif Address = 16#3E# then
            Shift_Out := Table (Byte (Bytes - 1) mod 8);
            if Chip.Has_Table_Fault and then Bytes = 6 then
               Shift_Out := Shift_Out and 16#7F#;
            end if;
         elsif Address + Byte (Bytes - 1) in Regs'Range then
            Shift_Out := Regs (Seen (Address + Byte (Bytes - 1)))
                         and not Chip.Stuck_Bits;
         end if;
      end if;
   end Take_Byte;

   procedure Set_CS (To : Level) is
      Is_Now : constant Boolean := To = Low;
   begin
      Advance (Pin_Ns);
      if Is_Now and then not Selected then
         N_Selections := N_Selections + 1;
         Bits := 0;
         Bytes := 0;
         if State = Stopped then
            State := Idle;
            Ready_At := (if Chip.Crystal_Restarts then Clock + Start_Time
                         else Nanoseconds'Last);
         end if;
         Shift_Out := Status_Byte (Reads => False);
      elsif Selected and then not Is_Now and then Will_Stop then
         State := Stopped;
         Will_Stop := False;
      end if;
      Selected := Is_Now;
   end Set_CS;

   procedure Set_MOSI (To : Level) is
   begin
      Advance (Pin_Ns);
      MOSI := To;
   end Set_MOSI;

   procedure Set_SCK (To : Level) is
   begin
      Advance (Pin_Ns);
      if Selected and then To /= SCK and then Chip.SO /= Cut then
         if not Is_Ready then
            Offend;
         elsif To = High then
            if Bits = 0 and then Bytes = 0 then
               Shift_Out := Status_Byte (Reads => False);
            end if;
            Shift_In := Shift_In * 2 + (if MOSI = High then 1 else 0);
         else
            Bits := Bits + 1;
            Shift_Out := Shift_Out * 2;
            if Bits = 8 then
               Bits := 0;
               Take_Byte;
            end if;
         end if;
      end if;
      SCK := To;
   end Set_SCK;

   function SO return Level is
   begin
      Advance (Pin_Ns);
      case Chip.SO is
         when Stuck_Low  => SO_Line := Low;
         when Stuck_High => SO_Line := High;
         when others =>
            if Selected and then Chip.SO = None then
               if Bits = 0 and then Bytes = 0 then  --  still changes
                  Shift_Out := Status_Byte (Reads => False);
               end if;
               SO_Line :=
                 (if not Is_Ready then High
                  elsif Shift_Out >= 128 then High else Low);
               if Is_Ready and then SCK = High then
                  N_Bits := N_Bits + 1;
                  if Chip.Flip_Every > 0
                    and then N_Bits mod Chip.Flip_Every = 0
                  then
                     SO_Line := (if SO_Line = High then Low else High);
                  end if;
               end if;
            elsif SO_Pull then
               SO_Line := High;
            end if;
      end case;
      return SO_Line;
   end SO;

   procedure Pull_SO_Up (On : Boolean) is
   begin
      Advance (Pin_Ns);
      SO_Pull := On;
      if On and then not Selected then
         SO_Line := High;
      end if;
   end Pull_SO_Up;

   procedure Discharge_SO is
   begin
      Advance (1 * Us);
      if Selected then
         Offend;
      end if;
      SO_Line := Low;
      SO_Pull := False;
   end Discharge_SO;

   function GDO0 return Level is
      Setting : constant Byte := Regs (IOCFG0) and 16#3F#;
      Inverted : constant Boolean := (Regs (IOCFG0) and 16#40#) /= 0;
      Value   : Boolean;
   begin
      Advance (400);
      case Chip.GDO0 is
         when Stuck_Low  => return Low;
         when Stuck_High => return High;
         when Cut        => return GDO0_Line;
         when None =>
            if Setting /= 16#2E# then
               Value :=
                 (case Setting is
                     when 16#3F# =>
                       Is_Ready and then
                       (Clock * Chip.Crystal_Hz / 96 / 1_000_000_000) mod 2
                       = 1,
                     when 16#0A# =>
                       State = Receiving and then Regs (FSCAL1) /= 16#3F#,
                     when others => False);
               GDO0_Line := (if Value /= Inverted then High else Low);
            end if;
            return GDO0_Line;
      end case;
   end GDO0;

   procedure Hold_Interrupts is
   begin
      if Int_Held then
         Offend;
      end if;
      Int_Held := True;
      Held_At := Clock;
   end Hold_Interrupts;

   procedure Allow_Interrupts is
   begin
      if not Int_Held or else Clock - Held_At > 32_000 * Us then
         Offend;
      end if;
      Int_Held := False;
   end Allow_Interrupts;

end Mock_CC2500;
