--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
package body Mock_LR12_Link
  with SPARK_Mode => Off     --  plain test double
is
   use type Machine.SPI.Transaction_Status;

   Slot_Us    : constant := 18_000;
   Chip_Us    : constant := 8;
   Turn_On_Us : constant := 90;           --  from idle to receiving

   Clock : Microseconds := 1_000_000;

   --  Chip registers used by name here
   IOCFG0 : constant := 16#02#;  FIFOTHR : constant := 16#03#;
   CHANNR : constant := 16#0A#;  FSCTRL0 : constant := 16#0C#;
   FSCAL1 : constant := 16#25#;

   type Radio_State is (Idle, Receiving, Calibrating, Overflowed);
   Regs  : array (Byte range 0 .. 16#2E#) of Byte := (others => 0);
   State : Radio_State := Idle;
   Since : Microseconds := 0;              --  in this state
   N_Uncalibrated, N_Overflows, N_Misreadings, N_Transmissions : Natural := 0;

   type FIFO_Place is mod 2 ** 6;
   RX_FIFO : array (FIFO_Place) of Byte := (others => 0);
   RX_From : FIFO_Place := 0;
   RX_Fill : Natural := 0;

   --  What it has received
   type Chip_Row is mod 2 ** 16;
   Last_Chips : Chip_Row := 0;
   N_Chips    : Natural := 0;              --  since it listens, up to 16
   Synced     : Boolean := False;
   N_In_Byte  : Natural := 0;

   Selected : Boolean := False;
   Have_Header : Boolean := False;
   Header : Byte := 0;

   Current : Mode := Off;
   Id_A, Id_B, Number : Byte := 0;
   Twelve : Boolean := True;
   Raw    : Values := (others => 1_024);
   Told   : Values := (others => 0);       --  1 .. 6: as last sent
   Was_Upper : array (Place) of Boolean := (others => False);
   Moves  : array (Place) of Boolean := (others => False);
   Audible_From : Integer := -128;
   Audible_To   : Integer := 127;
   To_Lose, To_Displace : Natural := 0;
   Is_Lost, Is_Displaced : Boolean := False;       --  the present packet
   Wrong_Chips : Per_Mille := 0;
   Slot       : Natural := 0;
   Slot_Start : Microseconds := 0;
   Next_Chip  : Microseconds := 0;         --  when it comes
   Air        : On_Air := (others => 0);
   N_Sent     : Natural := 0;

   Step : constant := 29;

   Seed : Long_Long_Integer := 4_711;
   function Draw (Below : Long_Long_Integer) return Long_Long_Integer is
   begin
      Seed := (Seed * 48_271) mod 2_147_483_647;
      return (Seed / 8) mod Below;
   end Draw;
   function Random return Byte is (Byte (Draw (256)));

   function Time return Microseconds is (Clock);

   function Hop (I : Natural) return Byte is
     (Byte ((I * 30 + (if I = 3 or else I = 23 then 1 else 0)) mod 235));

   function Calibration_Of (Channel : Byte) return Byte is
     (Channel xor 16#5A#);

   --  ---- The transmitter ----

   type Bytes is array (Natural range <>) of Byte;

   function Checksum (Data : Bytes; First : Byte) return Natural is
      Sum : Natural := Natural (First);
      T   : Natural;
   begin
      for B of Data loop
         T := Natural (Byte (Sum / 256) xor B);
         for K in 1 .. 8 loop
            if T mod 2 = 1 then
               T := Integer
                 (Chip_Row (T / 2) xor 16#8408#);
            else
               T := T / 2;
            end if;
         end loop;
         Sum := Integer (Chip_Row ((Sum * 256) mod 65_536) xor Chip_Row (T));
      end loop;
      return Sum;
   end Checksum;

   function Next_Packet return On_Air is
      P    : Bytes (0 .. 16) := (others => 0);
      Sent : Bytes (1 .. 23) := (others => 16#AA#);
      Out_Of : On_Air := (others => 0);
      At_Chip : Natural := 0;
      Sum  : Natural;

      procedure Send_Chip (High : Boolean) is
      begin
         if High then
            Out_Of (At_Chip / 8 + 1) := Out_Of (At_Chip / 8 + 1)
              + 2 ** (7 - At_Chip mod 8);
         end if;
         At_Chip := At_Chip + 1;
      end Send_Chip;

      Code : constant String := "11100010010";
      V    : Values := (others => 0);
   begin
      P (0) := 16#4E#;
      if Current = Binding then
         P (4) := Id_A;
         P (5) := Id_B;
         P (6) := Byte (Slot mod 10 * 5);
         for K in 0 .. 4 loop
            if Slot mod 10 * 5 + K < 47 then
               P (7 + K) := Hop (Slot mod 10 * 5 + K);
            end if;
         end loop;
         P (12) := 2;
         P (13) := Number;
         Sum := Checksum (P (1 .. 14), 0);
      else
         P (1) := Id_A;
         P (2) := Id_B;
         P (3) := 2;
         P (4) := Byte (Slot * Step mod 47 + Step mod 4 * 64);
         P (5) := Byte (Step / 4);
         for C in Place loop
            if Moves (C) then
               Raw (C) := (if Raw (C) mod 2 = 0 then Raw (C) + 1
                           else Raw (C) - 1);
            end if;
            if not Twelve or else Raw (C) /= Told (C) or else Was_Upper (C)
            then
               V (C) := Raw (C);
               Told (C) := Raw (C);
               Was_Upper (C) := False;
            else
               V (C) := 2_048 + Raw (C + 6);
               Was_Upper (C) := True;
            end if;
         end loop;
         for K in 0 .. 2 loop
            P (6 + 3 * K) := Byte (V (2 * K + 1) mod 256);
            P (7 + 3 * K) := Byte (V (2 * K + 1) / 256)
              + 16 * Byte (V (2 * K + 2) mod 16);
            P (8 + 3 * K) := Byte (V (2 * K + 2) / 16);
         end loop;
         Sum := Checksum (P (1 .. 14), Number);
      end if;
      P (15) := Byte (Sum / 256);
      P (16) := Byte (Sum mod 256);
      Sent (7 .. 23) := P;
      --  The preamble: lowest bit first, AA is 0, 1, 0, 1 ...
      for B of Sent loop
         for K in 0 .. 7 loop
            for C of Code loop
               Send_Chip ((C = '1') = (B / 2 ** K mod 2 = 1));
            end loop;
         end loop;
      end loop;
      for K in 1 .. 24 loop
         Send_Chip (K mod 2 = 0);
      end loop;
      return Out_Of;
   end Next_Packet;

   procedure Start_Slot is
   begin
      Air := Next_Packet;
      Is_Lost := To_Lose > 0;
      To_Lose := Integer'Max (0, To_Lose - 1);
      Is_Displaced := To_Displace > 0;
      To_Displace := Integer'Max (0, To_Displace - 1);
      if Current = Sending then
         N_Sent := N_Sent + 1;
      end if;
   end Start_Slot;

   function On_Channel return Byte is
     (if Current = Binding then 0 else Hop (Slot * Step mod 47));

   --  ---- The chip ----

   function Is_Set_Up return Boolean is
     (Regs (4) = 16#6F# and then Regs (5) = 16#12#
      and then Regs (7) = 0 and then Regs (8) = 2
      and then Regs (16#0D#) = 16#5C# and then Regs (16#0E#) = 16#76#
      and then Regs (16#0F#) = 16#27# and then Regs (16#10#) = 16#5C#
      and then Regs (16#11#) = 16#3B# and then Regs (16#12#) = 1
      and then Regs (16#13#) mod 4 = 3 and then Regs (16#14#) = 16#7A#
      and then Regs (16#15#) = 16#47#);

   function Is_Heard return Boolean is
      Offset : constant Integer :=
        (if Regs (FSCTRL0) >= 128 then Integer (Regs (FSCTRL0)) - 256
         else Integer (Regs (FSCTRL0)));
   begin
      return Current /= Off and then not Is_Lost
        and then Next_Chip >= Slot_Start
        and then Next_Chip < Slot_Start + 256 * 8 * Chip_Us
        and then Regs (CHANNR) = On_Channel
        and then Offset in Audible_From .. Audible_To;
   end Is_Heard;

   function Weight (C : Chip_Row) return Natural is
      N : Natural := 0;
   begin
      for K in 0 .. 15 loop
         N := N + Natural (C / 2 ** K mod 2);
      end loop;
      return N;
   end Weight;

   procedure Receive_Chip is
      At_Chip : Natural;
      Chip    : Chip_Row;
   begin
      if Is_Heard then
         At_Chip := Natural ((Next_Chip - Slot_Start) / Chip_Us);
         if Is_Displaced and then At_Chip in 1_290 .. 1_507 then
            At_Chip := At_Chip - 1;
         end if;
         Chip := Chip_Row
           (Air (At_Chip / 8 + 1) / 2 ** (7 - At_Chip mod 8) mod 2);
         if Wrong_Chips > 0
           and then Draw (1_000) < Long_Long_Integer (Wrong_Chips)
         then
            Chip := 1 - Chip;
         end if;
      else
         Chip := Chip_Row (Draw (2));
      end if;
      Last_Chips := Last_Chips * 2 + Chip;
      if not Synced then
         N_Chips := Integer'Min (16, N_Chips + 1);
         if N_Chips = 16 and then Weight (Last_Chips xor 16#6F12#) <= 1 then
            Synced := True;
            N_In_Byte := 0;
            if Regs (FSCAL1) /= Calibration_Of (Regs (CHANNR)) then
               N_Uncalibrated := N_Uncalibrated + 1;
            end if;
         end if;
      else
         N_In_Byte := N_In_Byte + 1;
         if N_In_Byte = 8 then
            N_In_Byte := 0;
            if RX_Fill = 64 then
               N_Overflows := N_Overflows + 1;
               State := Overflowed;
            else
               RX_FIFO (RX_From + FIFO_Place'Mod (RX_Fill)) :=
                 Byte (Last_Chips mod 256);
               RX_Fill := RX_Fill + 1;
            end if;
         end if;
      end if;
   end Receive_Chip;

   procedure Advance (Us : Microseconds) is
      Until_Time : constant Microseconds := Clock + Us;
   begin
      while Next_Chip <= Until_Time loop
         while Current /= Off and then Next_Chip >= Slot_Start + Slot_Us loop
            Slot_Start := Slot_Start + Slot_Us;
            Slot := Slot + 1;
            Start_Slot;
         end loop;
         if State = Receiving and then Next_Chip >= Since + Turn_On_Us
           and then Is_Set_Up
         then
            Receive_Chip;
         end if;
         Next_Chip := Next_Chip + Chip_Us;
      end loop;
      Clock := Until_Time;
      if State = Calibrating and then Clock - Since >= 721 then
         Regs (FSCAL1) := Calibration_Of (Regs (CHANNR));
         State := Idle;
      end if;
   end Advance;

   function Now return Ticks is
   begin
      Advance (5);
      return Ticks'Mod (Clock);
   end Now;

   procedure Delay_Us (Us : Machine.Microseconds) is
   begin
      Advance (Microseconds (Us));
   end Delay_Us;

   procedure Delay_Ms (Ms : Machine.Milliseconds) is
   begin
      Advance (Microseconds (Ms) * 1_000);
   end Delay_Ms;

   procedure Enter (S : Radio_State) is
   begin
      State := S;
      Since := Clock;
      Synced := False;
      N_Chips := 0;
   end Enter;

   procedure Strobe (S : Byte) is
   begin
      case S is
         when 16#30# =>
            Regs := (others => 0);
            Regs (4) := 16#D3#;
            Regs (5) := 16#91#;
            RX_Fill := 0;
            Enter (Idle);
         when 16#33# => Enter (Calibrating);
         when 16#34# =>
            if State = Idle then
               Enter (Receiving);
            end if;
         when 16#35# => N_Transmissions := N_Transmissions + 1;
         when 16#36# =>
            if State /= Overflowed then
               Enter (Idle);
            end if;
         when 16#3A# =>
            RX_Fill := 0;
            if State = Overflowed then
               Enter (Idle);
            end if;
         when others => null;
      end case;
   end Strobe;

   procedure Set_CS (To : Machine.GPIO.Level) is
   begin
      Selected := Machine.GPIO."=" (To, Machine.GPIO.Low);
      Have_Header := False;
   end Set_CS;

   function Transfer (Data : Byte) return Byte is
      Address : constant Byte := Header and 16#3F#;
      Reads   : constant Boolean := (Header and 16#80#) /= 0;
      Burst   : constant Boolean := (Header and 16#40#) /= 0;
      Result  : Byte := 0;
   begin
      Advance (25);
      if not Selected then
         return 16#FF#;
      elsif not Have_Header then
         Header := Data;
         Have_Header := True;
         if (Data and 16#3F#) in 16#30# .. 16#3D#
           and then (Data and 16#C0#) /= 16#C0#
         then
            Strobe (Data and 16#3F#);
         end if;
         return 0;
      end if;
      case Address is
         when 16#30# .. 16#3D# =>
            Result :=
              (if Address = 16#30# then 16#80#
               elsif Address = 16#34# then
                 (if Is_Heard then 16#E0# else 16#90#)   --  -88, -128 dBm
               else 0);
         when 16#3E# => null;
         when 16#3F# =>
            if not Reads then
               N_Transmissions := N_Transmissions + 1;
            else
               if RX_Fill = 0
                 or else (RX_Fill = 1 and then State = Receiving)
               then
                  N_Misreadings := N_Misreadings + 1;
               end if;
               if RX_Fill > 0 then
                  Result := RX_FIFO (RX_From);
                  RX_From := RX_From + 1;
                  RX_Fill := RX_Fill - 1;
               end if;
            end if;
         when others =>
            if Reads then
               Result := Regs (Address);
            else
               Regs (Address) := Data;
            end if;
      end case;
      if not Burst then
         Have_Header := False;
      end if;
      return Result;
   end Transfer;

   procedure Exchange (TX : Byte_Array; RX : out Byte_Array;
                       Timeout_Ms : Machine.Milliseconds;
                       Status : in out Machine.SPI.Transaction_Status)
   is
      pragma Unreferenced (Timeout_Ms);
   begin
      RX := (others => 0);
      if Status = Machine.SPI.Ok then
         for I in TX'Range loop
            RX (RX'First + I - TX'First) := Transfer (TX (I));
         end loop;
      end if;
   end Exchange;

   --  Whole packets, as the other protocols want them, never come: LR12 is
   --  noise to the chip then.
   function GDO0 return Machine.GPIO.Level is
     (if Regs (IOCFG0) = 0
        and then RX_Fill >= 4 * (Natural (Regs (FIFOTHR) mod 16) + 1)
      then Machine.GPIO.High else Machine.GPIO.Low);

   procedure Power_Up is
   begin
      Strobe (16#30#);
      N_Uncalibrated := 0;
      N_Overflows := 0;
      N_Misreadings := 0;
   end Power_Up;

   procedure Transmit (What : Mode) is
   begin
      Current := What;
      Slot := 0;
      Slot_Start := Clock;
      N_Sent := 0;
      if What /= Off then
         Start_Slot;
      end if;
   end Transmit;

   procedure Set_Id (A, B : Byte) is
   begin
      Id_A := A;
      Id_B := B;
   end Set_Id;

   procedure Set_Receiver_Number (To : Byte) is
   begin
      Number := To;
   end Set_Receiver_Number;

   procedure Set_Twelve (On : Boolean) is
   begin
      Twelve := On;
   end Set_Twelve;

   procedure Set_Values (V : Values) is
   begin
      Raw := V;
   end Set_Values;

   procedure Move_Stick (C : Place; On : Boolean) is
   begin
      Moves (C) := On;
   end Move_Stick;

   procedure Set_Audible_Offsets (From, To : Integer) is
   begin
      Audible_From := From;
      Audible_To := To;
   end Set_Audible_Offsets;

   procedure Lose (Packets : Natural) is
   begin
      To_Lose := Packets;
   end Lose;

   procedure Displace (Packets : Natural) is
   begin
      To_Displace := Packets;
   end Displace;

   procedure Set_Wrong_Chips (To : Per_Mille) is
   begin
      Wrong_Chips := To;
   end Set_Wrong_Chips;

   function Uncalibrated return Natural is (N_Uncalibrated);
   function Overflows return Natural is (N_Overflows);
   function Misreadings return Natural is (N_Misreadings);
   function Transmissions return Natural is (N_Transmissions);
   function Sent return Natural is (N_Sent);
end Mock_LR12_Link;
