--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with Interfaces; use Interfaces;
package body Mock_D16_Link
  with SPARK_Mode => Off     --  plain test double
is
   use type Machine.SPI.Transaction_Status;

   Slot_Us : constant := 9_000;

   Clock : Microseconds := 1_000_000;
   Byte_Time : Microseconds := 25;

   --  Chip registers used by name here
   PKTLEN   : constant := 16#06#;  PKTCTRL1 : constant := 16#07#;
   PKTCTRL0 : constant := 16#08#;  ADDR     : constant := 16#09#;
   CHANNR   : constant := 16#0A#;  FSCTRL1  : constant := 16#0B#;
   FSCTRL0  : constant := 16#0C#;  FREQ2    : constant := 16#0D#;
   FREQ1    : constant := 16#0E#;  FREQ0    : constant := 16#0F#;
   MDMCFG4  : constant := 16#10#;  MDMCFG3  : constant := 16#11#;
   MDMCFG2  : constant := 16#12#;  DEVIATN  : constant := 16#15#;
   FSCAL1   : constant := 16#25#;

   type Radio_State is (Idle, Receiving, Calibrating, Transmitting);
   Regs  : array (Byte range 0 .. 16#2E#) of Byte := (others => 0);
   State : Radio_State := Idle;
   Since : Microseconds := 0;              --  in this state
   Until_Sent : Microseconds := 0;
   Uncal, Under : Natural := 0;

   RX_FIFO : Byte_Array (1 .. 64) := (others => 0);
   RX_Fill, RX_Read : Natural := 0;
   TX_FIFO : Byte_Array (1 .. 64) := (others => 0);
   TX_Fill : Natural := 0;

   Selected : Boolean := False;
   Have_Header : Boolean := False;
   Header : Byte := 0;
   Is_Dead : Boolean := False;

   Kind    : Variant := LBT_1;
   Current : Mode := Off;
   Id_A, Id_B : Byte := 0;
   Id_C    : constant Byte := 2;
   Number  : Byte := 0;
   No_Telemetry, Upper : Boolean := False;
   Uppers  : Upper_Count := 0;             --  in every second packet
   Way     : Scheme := By_Packet;
   type Bank_Of_Places is array (Place) of Boolean;
   Was_Upper : Bank_Of_Places := (others => False);   --  in the last packet
   Moving    : Bank_Of_Places := (others => False);
   Told      : array (Place) of Natural := (others => 0);   --  lower values
   Raw     : Values := (others => 1_024);
   Settings     : Values := (others => 0);
   Has_Failsafe : Boolean := False;
   Until_Burst  : Natural := 0;            --  packets
   In_Burst     : Natural := 0;            --  0, or the next channel's setting
   Audible_From : Integer := -128;
   Audible_To   : Integer := 127;
   To_Lose, To_Spoil, To_Ignore : Natural := 0;

   Skip : constant := 29;
   Hop_No   : Natural := 0;                --  0 .. 46
   Fragment : Natural := 0;                --  0 .. 9
   Second_Half : Boolean := False;         --  channels 9 to 16 are next
   Slot_Start  : Microseconds := 0;        --  when the packet goes on air
   N_Sent, N_Delivered, N_Heard, N_Missed, N_Order, N_Again : Natural := 0;
   Reply : Byte_Array (1 .. 15) := (others => 0);
   RSSI, Voltage : Natural := 0;

   --  Sequence numbers. Expected: the next one from the receiver, or 8 while
   --  the start is being negotiated. Own: ours, 8 until the receiver spoke.
   Expected : Byte := 0;
   Own      : Byte := 8;

   function Time return Microseconds is (Clock);

   --  ---- Durations ----

   function Bits_Us (Bytes : Natural) return Microseconds is
     (Microseconds
        (Float (8 * Bytes) * 1_000_000.0
         / (case Kind is when LBT_1 | LBT_2 => 99_975.0,
                         when FCC_1 => 70_022.0, when FCC_2 => 76_965.0)));
   function Chip_Checksum return Natural is
     (if Kind in LBT_2 | FCC_2 then 2 else 0);
   function Length return Natural is (if Kind = LBT_1 then 32 else 29);
   --  Four bytes preamble and four sync word before each packet.
   function Packet_Us return Microseconds is
     (Bits_Us (8 + 1 + Length + Chip_Checksum));
   function Reply_Us return Microseconds is
     (Bits_Us (8 + 15 + Chip_Checksum));
   --  The transmitter's own times, from the start of its packet.
   function Listens_From return Microseconds is
     (if Kind in LBT_1 | LBT_2 then 4_000 else 5_200);
   function Listens_To return Microseconds is
     (if Kind in LBT_1 | LBT_2 then 8_110 else 8_510);

   --  ---- Checksum: bit by bit ----

   function Check (Data : Byte_Array) return Unsigned_16 is
      Sum   : Unsigned_16 := 0;
      Entry_Value : Unsigned_16;
   begin
      for B of Data loop
         Entry_Value := Shift_Right (Sum, 8) xor Unsigned_16 (B);
         for Bit in 1 .. 8 loop
            Entry_Value :=
              (if (Entry_Value and 1) = 1
               then Shift_Right (Entry_Value, 1) xor 16#8408#
               else Shift_Right (Entry_Value, 1));
         end loop;
         Sum := Shift_Left (Sum, 8) xor Entry_Value;
      end loop;
      return Sum;
   end Check;

   --  ---- Hop table ----

   function Hop (I : Natural) return Byte is
      Id : constant Natural := Natural (Id_B) * 256 + Natural (Id_A);
      Distance : Natural := Id mod 46 + 1;
      C        : Natural;
      type List is array (Positive range <>) of Natural;
      LBT_By_2 : constant List := (0, 1, 43, 44, 87, 88, 129, 130, 173, 174);
      LBT_By_3 : constant List := (216, 217, 218);
      FCC_By_2 : constant List :=
        (3, 4, 46, 47, 90, 91, 133, 134, 176, 177, 220, 221);
      function Is_In (L : List) return Boolean is
        (for some X of L => X = C);
   begin
      if I > 46 then
         return 0;
      elsif Kind in LBT_1 | FCC_1 then     --  any table will do: it is sent
         return Byte ((I * 30 + (if I = 3 or else I = 23 then 1 else 0))
                      mod 235);
      end if;
      if Distance = 12 or else Distance = 35 then
         Distance := Distance + 1;
      end if;
      C := 5 * (Distance * I mod 47) + Id mod 5;
      if Kind = LBT_2 then
         C := C + (if Is_In (LBT_By_2) then 2 elsif Is_In (LBT_By_3) then 3
                   else 0);
      elsif Is_In (FCC_By_2) then
         C := C + 2;
      end if;
      return Byte (C);
   end Hop;

   function Calibration_Of (Channel : Byte) return Byte is
     (Channel xor 16#5A#);

   function Channel_Now return Byte is
     (if Current = Binding then 0 else Hop (Hop_No));

   --  Do both ends modulate alike?
   function Same_Modem return Boolean is
      type Setting is record
         Reg, LBT, FCC : Byte;
      end record;
      Want : constant array (1 .. 9) of Setting :=
        ((FSCTRL1, 16#08#, 16#0A#), (FREQ2,   16#5C#, 16#5C#),
         (FREQ1,   16#80#, 16#76#), (FREQ0,   16#00#, 16#27#),
         (MDMCFG4, 16#7B#, 16#7B#), (MDMCFG2, 16#03#, 16#13#),
         (DEVIATN, 16#53#, 16#51#), (16#13#,  16#23#, 16#23#),
         (16#14#,  16#7A#, 16#7A#));
   begin
      return (for all W of Want =>
                Regs (W.Reg) = (if Kind in LBT_1 | LBT_2 then W.LBT
                                else W.FCC))
        and then Regs (MDMCFG3) =
          (case Kind is when LBT_1 | LBT_2 => 16#F8#,
                        when FCC_1 => 16#61#, when FCC_2 => 16#84#);
   end Same_Modem;

   --  ---- Packets ----

   procedure Send_Packet is
      Last : constant Positive := Length + 1;         --  without status
      P    : Byte_Array (1 .. Last + 2) := (others => 0);
      Offset : constant Integer :=
        (if Regs (FSCTRL0) >= 128 then Integer (Regs (FSCTRL0)) - 256
         else Integer (Regs (FSCTRL0)));
      Sum    : Unsigned_16;
      Mark   : constant Byte_Array (1 .. 4) :=
        (16#55#, 16#AA#, 16#5A#, 16#A5#);

      type Place_Values is array (Place) of Unsigned_32;
      V : Place_Values;

      procedure Choose (C : Place) is
         Is_Upper : constant Boolean :=
           (case Way is
               when By_Packet => Second_Half and then C <= Uppers,
               when By_Place  =>
                 Raw (C) = Told (C) and then not Was_Upper (C));
      begin
         if not Is_Upper then
            V (C) := Unsigned_32 (Raw (C));
            Told (C) := Raw (C);
         elsif C <= Uppers then
            V (C) := 2_048 + Unsigned_32 (Raw (8 + C));
         else
            V (C) := 2_048;                    --  there is no such channel
         end if;
         Was_Upper (C) := Is_Upper;
         if Moving (C) then
            Raw (C) := (if Raw (C) mod 2 = 0 then Raw (C) + 1 else Raw (C) - 1);
         end if;
      end Choose;
      Pair : Unsigned_32;
   begin
      P (1) := Byte (Length);
      if Current = Binding then
         P (2) := 3;
         P (3) := 1;
         P (4) := Id_A;
         P (5) := Id_B;
         if Kind in LBT_1 | FCC_1 then
            P (6) := Byte (Fragment * 5);
            for I in 0 .. 4 loop
               P (7 + I) := Hop (Fragment * 5 + I);
            end loop;
            P (12) := Id_C;
            P (13) := Number;
            if No_Telemetry then
               P (14 .. 17) := Mark;
            end if;
            if Upper then
               P (18 .. 21) := Mark;
            end if;
         else
            P (6) := Id_C;
            P (7) := Number;
            --  The unknown bytes: as in a packet that was seen on air.
            P (8 .. 24) := (16#00#, 16#32#, 16#0B#, 16#00#, 16#00#, 16#A8#,
                            16#26#, 16#28#, 16#01#, 16#A1#, 16#00#, 16#00#,
                            16#00#, 16#3E#, 16#F6#, 16#87#, 16#C7#);
            P (8) := P (8) or (if No_Telemetry then 16#40# else 0)
              or (if Upper then 16#80# else 0);
            for I in 4 .. Last - 2 loop
               P (I) := P (I) xor 16#A7#;
            end loop;
         end if;
      else
         N_Sent := N_Sent + 1;
         P (2) := Id_A;
         P (3) := Id_B;
         P (4) := Id_C;
         P (5) := Byte (Skip mod 4 * 64 + Hop_No);
         P (6) := Byte (Skip / 4);
         P (7) := Number;
         for C in Place loop
            Choose (C);
         end loop;
         if Has_Failsafe and then In_Burst = 0 then
            if Until_Burst = 0 then
               In_Burst := 1;
               Until_Burst := Failsafe_Period;
            end if;
            Until_Burst := Until_Burst - 1;
         end if;
         if In_Burst > 0 then
            P (8) := 16#10# + 2 * Byte ((In_Burst - 1) mod 8);
            V ((In_Burst - 1) mod 8 + 1) :=
              Unsigned_32 (Settings (In_Burst))
              + (if In_Burst > 8 then 2_048 else 0);
            In_Burst := (if In_Burst = 8 + Uppers then 0 else In_Burst + 1);
         end if;
         for I in 0 .. 3 loop
            Pair := V (2 * I + 1) or Shift_Left (V (2 * I + 2), 12);
            P (10 + 3 * I) := Byte (Pair and 16#FF#);
            P (11 + 3 * I) := Byte (Shift_Right (Pair, 8) and 16#FF#);
            P (12 + 3 * I) := Byte (Shift_Right (Pair, 16));
         end loop;
         P (22) := Expected * 16 + Own;
         Second_Half := not Second_Half;
      end if;
      Sum := Check (P (4 .. Last - 2));
      P (Last - 1) := Byte (Shift_Right (Sum, 8));
      P (Last) := Byte (Sum and 16#FF#);
      P (Last + 1) := 16#E0#;              --  -32 / 2 - 72 = -88 dBm
      P (Last + 2) := 16#80# or 16#30#;

      if To_Lose > 0 then
         To_Lose := To_Lose - 1;
      elsif State = Receiving
        and then Since <= Slot_Start + Bits_Us (2)
        and then Regs (CHANNR) = Channel_Now
        and then Same_Modem
        and then Regs (PKTLEN) >= P (1)
        --  A receiver may leave out the chip's checksum, not add it.
        and then not ((Regs (PKTCTRL0) and 4) /= 0 and then Chip_Checksum = 0)
        and then Offset in Audible_From .. Audible_To
        and then (Regs (PKTCTRL1) mod 4 = 0 or else Regs (ADDR) = P (2))
      then
         if Regs (FSCAL1) /= Calibration_Of (Regs (CHANNR)) then
            Uncal := Uncal + 1;
         end if;
         if To_Spoil > 0 then
            To_Spoil := To_Spoil - 1;
            P (15) := P (15) xor 16#10#;
         elsif Current = Sending then
            N_Delivered := N_Delivered + 1;
         end if;
         if RX_Fill + P'Length <= 64 then
            RX_FIFO (RX_Fill + 1 .. RX_Fill + P'Length) := P;
            RX_Fill := RX_Fill + P'Length;
         end if;
      end if;
   end Send_Packet;

   --  What the transmitter does with a reply.
   procedure Take_Reply (R : Byte_Array) is
      Seq : constant Byte := R (6);
      Asks_For : constant Byte := Seq / 16;
   begin
      Reply := R;
      if R (5) >= 128 then
         RSSI := Natural (R (5)) - 128;
      else
         Voltage := Natural (R (5));
      end if;
      if (Seq and 16#08#) /= 0 then        --  a new start
         Expected := 8;
      elsif (Seq and 3) = (Expected and 3) then
         Expected := (Expected + 1) and 3;
      else
         N_Order := N_Order + 1;
         Expected := (Expected and 3) or 4;
      end if;
      if (Asks_For and 8) /= 0 then
         Own := 0;
      elsif (Asks_For and 4) /= 0 then
         N_Again := N_Again + 1;
      elsif Own /= 8 and then Asks_For = ((Own + 1) and 3) then
         Own := Asks_For;
      else
         N_Again := N_Again + 1;
      end if;
   end Take_Reply;

   procedure Start_Reply is
      Begins : constant Microseconds := Clock + 90;       --  the synthesizer
      Early  : constant Microseconds := Bits_Us (2);      --  of the preamble
   begin
      if Current = Sending
        and then Begins + Early >= Slot_Start + Listens_From
        and then Begins + Reply_Us <= Slot_Start + Listens_To
        and then Regs (CHANNR) = Channel_Now
        and then TX_Fill = 15
        and then Same_Modem
        and then ((Regs (PKTCTRL0) and 4) /= 0) = (Chip_Checksum > 0)
        and then TX_FIFO (1 .. 4) = (14, Id_A, Id_B, Id_C)
        and then Check (TX_FIFO (4 .. 13)) =
                 Unsigned_16 (TX_FIFO (14)) * 256 + Unsigned_16 (TX_FIFO (15))
      then
         if To_Ignore > 0 then
            To_Ignore := To_Ignore - 1;
         else
            N_Heard := N_Heard + 1;
            Take_Reply (TX_FIFO (1 .. 15));
         end if;
      else
         N_Missed := N_Missed + 1;
      end if;
      if Regs (FSCAL1) /= Calibration_Of (Regs (CHANNR)) then
         Uncal := Uncal + 1;
      end if;
      TX_Fill := 0;
      Until_Sent := Begins + Reply_Us;
   end Start_Reply;

   --  ---- Time ----

   Packet_Pending : Boolean := False;      --  this slot's, not yet complete

   procedure Advance (Us : Microseconds) is
      Until_Time : constant Microseconds := Clock + Us;
   begin
      loop
         if Current = Off then
            exit;
         elsif Packet_Pending then
            exit when Slot_Start + Packet_Us > Until_Time;
            Clock := Slot_Start + Packet_Us;
            Send_Packet;
            Packet_Pending := False;
         else
            exit when Slot_Start + Slot_Us > Until_Time;
            Slot_Start := Slot_Start + Slot_Us;
            Hop_No := (Hop_No + Skip) mod 47;
            Fragment := (Fragment + 1) mod 10;
            Packet_Pending := True;
         end if;
      end loop;
      Clock := Until_Time;
      if State = Transmitting and then Clock >= Until_Sent then
         State := Idle;
      elsif State = Calibrating and then Clock - Since >= 721 then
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

   --  ---- Chip ----

   procedure Enter (S : Radio_State) is
   begin
      State := S;
      Since := Clock;
   end Enter;

   procedure Strobe (S : Byte) is
   begin
      case S is
         when 16#30# =>
            Regs := (others => 0);
            RX_Fill := 0; RX_Read := 0; TX_Fill := 0;
            Enter (Idle);
         when 16#33# => Enter (Calibrating);
         when 16#34# => Enter (Receiving);
         when 16#35# => Start_Reply; Enter (Transmitting);
         when 16#36# => Enter (Idle);
         when 16#3A# => RX_Fill := 0; RX_Read := 0;
         when 16#3B# => TX_Fill := 0;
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
      Advance (Byte_Time);
      if not Selected then
         return 16#FF#;
      elsif Is_Dead then
         return 0;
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
            Result := (if Address = 16#30# then 16#80# else 0);
         when 16#3E# => null;
         when 16#3F# =>
            if not Reads then
               TX_Fill := TX_Fill + 1;
               TX_FIFO (TX_Fill) := Data;
            elsif RX_Read < RX_Fill then
               RX_Read := RX_Read + 1;
               Result := RX_FIFO (RX_Read);
               if RX_Read = RX_Fill then
                  RX_Read := 0;
                  RX_Fill := 0;
               end if;
            else
               Under := Under + 1;
            end if;
         when others =>
            if Reads then
               Result := Regs (Address);
            else
               Regs (Address) := Data;
               if Address = CHANNR or else Address = FSCTRL0 then
                  Since := Clock;          --  the synthesizer moves
               end if;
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

   function GDO0 return Machine.GPIO.Level is
     (if RX_Fill > RX_Read then Machine.GPIO.High else Machine.GPIO.Low);

   procedure Power_Up is
   begin
      Strobe (16#30#);
      Uncal := 0;
      Under := 0;
   end Power_Up;

   procedure Set_Dead (Dead : Boolean) is
   begin
      Is_Dead := Dead;
   end Set_Dead;

   --  ---- Settings and counts ----

   procedure Set_Byte_Time (Us : Microseconds) is
   begin
      Byte_Time := Us;
   end Set_Byte_Time;

   procedure Set_Variant (V : Variant) is
   begin
      Kind := V;
   end Set_Variant;

   procedure Transmit (What : Mode) is
   begin
      Current := What;
      Hop_No := 0;
      Fragment := 0;
      Slot_Start := Clock;
      Packet_Pending := What /= Off;
      Expected := 0;
      Own := 8;
      N_Sent := 0; N_Delivered := 0; N_Heard := 0; N_Missed := 0;
      N_Order := 0; N_Again := 0;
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

   procedure Set_Bind_Flags (Telemetry_Off, Upper_Bank : Boolean) is
   begin
      No_Telemetry := Telemetry_Off;
      Upper := Upper_Bank;
   end Set_Bind_Flags;

   procedure Set_Sixteen (On : Boolean) is
   begin
      Uppers := (if On then 8 else 0);
   end Set_Sixteen;

   procedure Set_Upper (Count : Upper_Count) is
   begin
      Uppers := Count;
   end Set_Upper;

   procedure Set_Scheme (To : Scheme) is
   begin
      Way := To;
      --  Out of step with each other.
      Was_Upper := (1 | 2 | 4 => True, others => False);
      for C in Place loop
         Told (C) := Raw (C);
      end loop;
   end Set_Scheme;

   procedure Move_Stick (C : Place; On : Boolean) is
   begin
      Moving (C) := On;
   end Move_Stick;

   procedure Set_Values (V : Values) is
   begin
      Raw := V;
   end Set_Values;

   procedure Set_Failsafe (V : Values) is
   begin
      Settings := V;
      if not Has_Failsafe then
         Has_Failsafe := True;
         Until_Burst := Failsafe_Period / 2;
      end if;
   end Set_Failsafe;

   procedure Stop_Failsafe is
   begin
      Has_Failsafe := False;
      In_Burst := 0;
   end Stop_Failsafe;

   function Failsafe_Sent return Natural is (In_Burst);

   procedure Set_Audible_Offsets (From, To : Integer) is
   begin
      Audible_From := From;
      Audible_To := To;
   end Set_Audible_Offsets;

   procedure Lose (Packets : Natural) is
   begin
      To_Lose := Packets;
   end Lose;

   procedure Spoil (Packets : Natural) is
   begin
      To_Spoil := Packets;
   end Spoil;

   procedure Deafen (Replies : Natural) is
   begin
      To_Ignore := Replies;
   end Deafen;

   function Uncalibrated_Hops return Natural is (Uncal);
   function Underflows return Natural is (Under);
   function Sent return Natural is (N_Sent);
   function Delivered return Natural is (N_Delivered);
   function Replies_Heard return Natural is (N_Heard);
   function Replies_Missed return Natural is (N_Missed);
   function Last_Reply return Byte_Array is (Reply);
   function Out_Of_Sequence return Natural is (N_Order);
   function Asked_Again return Natural is (N_Again);
   function Last_RSSI return Natural is (RSSI);
   function Last_Voltage return Natural is (Voltage);
end Mock_D16_Link;
