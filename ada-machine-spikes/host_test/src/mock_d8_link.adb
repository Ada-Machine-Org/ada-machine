--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
package body Mock_D8_Link
  with SPARK_Mode => Off     --  plain test double
is
   use type Machine.SPI.Transaction_Status;

   Slot_Us    : constant := 9_000;
   Air_Us     : constant := 7_200;        --  (4 + 4 + 18 + 2) bytes, 31 kBaud
   Preamble   : constant := 500;          --  may be missed of a packet

   Clock : Microseconds := 1_000_000;

   --  Chip registers used by name here
   ADDR : constant := 16#09#;  CHANNR : constant := 16#0A#;
   FSCTRL0 : constant := 16#0C#;  PKTCTRL1 : constant := 16#07#;
   FSCAL3 : constant := 16#23#;  FSCAL1 : constant := 16#25#;

   type Radio_State is (Idle, Receiving, Calibrating, Transmitting);
   Part  : Byte := 16#80#;
   Regs  : array (Byte range 0 .. 16#2E#) of Byte := (others => 0);
   State : Radio_State := Idle;
   Since : Microseconds := 0;              --  in this state
   Uncal : Natural := 0;

   RX_FIFO : Byte_Array (1 .. 64) := (others => 0);
   RX_Fill, RX_Read : Natural := 0;
   TX_FIFO : Byte_Array (1 .. 64) := (others => 0);
   TX_Fill : Natural := 0;

   Selected : Boolean := False;
   Have_Header : Boolean := False;
   Header : Byte := 0;

   Current : Mode := Off;
   Id_A, Id_B : Byte := 0;
   Raw : Widths := (others => 2_250);
   Audible_From : Integer := -128;
   Audible_To   : Integer := 127;
   To_Lose : Natural := 0;
   Slot : Natural := 0;                    --  0 .. 187; bind: 0 .. 9
   Slot_Start : Microseconds := 0;
   Slot_Echo : Byte := 0;
   N_Sent, N_Delivered, N_Heard, N_Missed : Natural := 0;
   Reply : Byte_Array (1 .. 18) := (others => 0);

   function Time return Microseconds is (Clock);

   function Hop (I : Natural) return Byte is
     (Byte ((I * 30 + (if I = 3 or else I = 23 then 1 else 0)) mod 235));

   function Calibration_Of (Channel : Byte) return Byte is
     (Channel xor 16#5A#);

   function On_Channel return Byte is (Regs (CHANNR));
   function Channel_Now return Byte is
     (if Current = Binding then 0 else Hop (Slot mod 47));

   procedure Send_Packet is
      P : Byte_Array (1 .. 20) := (others => 0);
      Offset : constant Integer :=
        (if Regs (FSCTRL0) >= 128 then Integer (Regs (FSCTRL0)) - 256
         else Integer (Regs (FSCTRL0)));
      function Low (C : Positive) return Byte is (Byte (Raw (C) mod 256));
      function High (C : Positive) return Byte is
        (Byte (Raw (C) / 256 + 16 * (Raw (C + 1) / 256)));
   begin
      P (1) := 17;
      if Current = Binding then
         P (2) := 3;
         P (3) := 1;
         P (4) := Id_A;
         P (5) := Id_B;
         P (6) := Byte (Slot * 5);
         for I in 0 .. 4 loop
            P (7 + I) := (if Slot * 5 + I < 47 then Hop (Slot * 5 + I) else 0);
         end loop;
         P (18) := 1;
      else
         N_Sent := N_Sent + 1;
         P (2) := Id_A;
         P (3) := Id_B;
         P (4) := Byte (Slot);
         Slot_Echo := Byte (Slot / 4);
         P (5) := Slot_Echo;
         P (6) := 1;
         for C in 1 .. 4 loop
            P (6 + C)  := Low (C);
            P (12 + C) := Low (4 + C);
         end loop;
         P (11) := High (1);
         P (12) := High (3);
         P (17) := High (5);
         P (18) := High (7);
      end if;
      P (19) := 16#E0#;                    --  -32 / 2 - 72 = -88 dBm
      P (20) := 16#80# or 16#30#;

      if To_Lose > 0 then
         To_Lose := To_Lose - 1;
      elsif State = Receiving
        and then Since <= Slot_Start + Preamble
        and then On_Channel = Channel_Now
        and then Offset in Audible_From .. Audible_To
        and then (Regs (PKTCTRL1) mod 4 = 0 or else Regs (ADDR) = P (2))
      then
         if Regs (FSCAL1) /= Calibration_Of (On_Channel) then
            Uncal := Uncal + 1;
         end if;
         if Current = Sending then
            N_Delivered := N_Delivered + 1;
         end if;
         if RX_Fill + 20 <= 64 then
            RX_FIFO (RX_Fill + 1 .. RX_Fill + 20) := P;
            RX_Fill := RX_Fill + 20;
         end if;
      end if;
   end Send_Packet;

   Packet_Pending : Boolean := False;      --  this slot's, not yet complete

   procedure Advance (Us : Microseconds) is
      Until_Time : constant Microseconds := Clock + Us;
   begin
      loop
         if Current = Off then
            exit;
         elsif Packet_Pending then
            exit when Slot_Start + Air_Us > Until_Time;
            Clock := Slot_Start + Air_Us;
            Send_Packet;
            Packet_Pending := False;
         else
            exit when Slot_Start + Slot_Us > Until_Time;
            Slot_Start := Slot_Start + Slot_Us;
            Slot := (Slot + 1) mod (if Current = Binding then 10 else 188);
            Packet_Pending := Current = Binding or else Slot mod 4 /= 3;
         end if;
      end loop;
      Clock := Until_Time;
      if State = Transmitting and then Clock - Since >= Air_Us then
         State := Idle;
      elsif State = Calibrating and then Clock - Since >= 721 then
         Regs (FSCAL1) := Calibration_Of (On_Channel);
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
   end Enter;

   procedure Start_Reply is
      --  The reply is for the telemetry slot that begins about now.
      Next   : constant Boolean := not (Slot mod 4 = 3);
      Begins : constant Microseconds :=
        (if Next then Slot_Start + Slot_Us else Slot_Start);
      Number : constant Natural := (if Next then (Slot + 1) mod 188 else Slot);
   begin
      if Current = Sending and then Number mod 4 = 3
        and then Clock + 600 >= Begins and then Clock <= Begins + Preamble
        and then On_Channel = Hop (Number mod 47)
        and then TX_Fill = 18
      then
         N_Heard := N_Heard + 1;
         Reply := TX_FIFO (1 .. 18);
      else
         N_Missed := N_Missed + 1;
      end if;
      if Regs (FSCAL1) /= Calibration_Of (On_Channel) then
         Uncal := Uncal + 1;
      end if;
      TX_Fill := 0;
      Enter (Transmitting);
   end Start_Reply;

   procedure Strobe (S : Byte) is
   begin
      case S is
         when 16#30# =>
            Regs := (others => 0);
            RX_Fill := 0; RX_Read := 0; TX_Fill := 0;
            Enter (Idle);
         when 16#33# => Enter (Calibrating);
         when 16#34# => Enter (Receiving);
         when 16#35# => Start_Reply;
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
            Result := (if Address = 16#30# then Part else 0);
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

   procedure Power_Up (Part_Number : Byte := 16#80#) is
   begin
      Strobe (16#30#);
      Part := Part_Number;
      Uncal := 0;
      Regs (FSCAL3) := 0;
   end Power_Up;

   procedure Transmit (What : Mode) is
   begin
      Current := What;
      Slot := 0;
      Slot_Start := Clock;
      Packet_Pending := What /= Off;
      N_Sent := 0; N_Delivered := 0; N_Heard := 0; N_Missed := 0;
   end Transmit;

   procedure Set_Id (A, B : Byte) is
   begin
      Id_A := A;
      Id_B := B;
   end Set_Id;

   procedure Set_Widths (W : Widths) is
   begin
      Raw := W;
   end Set_Widths;

   procedure Set_Audible_Offsets (From, To : Integer) is
   begin
      Audible_From := From;
      Audible_To := To;
   end Set_Audible_Offsets;

   procedure Lose (Packets : Natural) is
   begin
      To_Lose := Packets;
   end Lose;

   function Uncalibrated_Hops return Natural is (Uncal);
   function Sent return Natural is (N_Sent);
   function Delivered return Natural is (N_Delivered);
   function Replies_Heard return Natural is (N_Heard);
   function Replies_Missed return Natural is (N_Missed);
   function Last_Reply return Byte_Array is (Reply);
   function Last_Echo return Byte is (Slot_Echo);
end Mock_D8_Link;
