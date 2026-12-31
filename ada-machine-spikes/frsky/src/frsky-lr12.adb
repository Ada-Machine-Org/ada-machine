--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with FrSky.D16;
package body FrSky.LR12
  with SPARK_Mode
is

   --  ---- Chips to bits ----

   --  The AVR has 1024 cycles for the eight chips of a byte, and a third of
   --  them goes into reading it. So: tables, bytes, and No_Inline, because
   --  put together these procedures need more registers than there are.

   type Nibble is mod 2 ** 4 with Size => 8;
   Set_Bits : constant array (Nibble) of Byte :=
     (0, 1, 1, 2, 1, 2, 2, 3, 1, 2, 2, 3, 2, 3, 3, 4);

   One_Low  : constant Byte := Byte (One mod 256);
   One_High : constant Byte := Byte (One / 256);

   procedure Despread (Row : Chip_Row; Is_One : out Boolean;
                       Wrong : out Mismatch)
   is
      Low  : constant Byte := Byte (Row mod 256) xor One_Low;
      High : constant Byte := Byte (Row / 256) xor One_High;
      --  Chips that are not those of a 1
      N    : constant Byte :=
        Set_Bits (Nibble (Low mod 16)) + Set_Bits (Nibble (Low / 16))
        + Set_Bits (Nibble (High mod 8));
      pragma Assert (High mod 8 < 8);
   begin
      pragma Assert (N <= Chips_Per_Bit);
      Is_One := N <= Byte (Mismatch'Last);
      Wrong := Mismatch (if Is_One then N else Chips_Per_Bit - N);
   end Despread;

   procedure Start_Packet (A : in out Assembly) is
   begin
      A.Chips := 0;
      A.Bits := 0;
      A.Uncertain := 0;
      A.Waited := 0;
      A.Has_Begun := False;
   end Start_Packet;

   --  A.Row has a whole bit. How: Incomplete, or what comes instead.
   --
   --  The contracts are there for GNATprove: without one it would put the
   --  procedures together too, and unroll the loops over 64 chips.
   procedure Take_Bit (A : in out Assembly; How : in out Progress)
     with No_Inline, Global => null;

   procedure Take_Bit (A : in out Assembly; How : in out Progress) is
      type Sum is range 0 .. Most + 5;
      Is_One : Boolean;
      Wrong  : Mismatch;
      Total  : Sum;
   begin
      Despread (A.Row, Is_One, Wrong);
      A.Window := A.Window / 2 + (if Is_One then 16#80# else 0);

      Total := Sum (A.Uncertain) + Sum (Wrong);
      if Total <= Usual then
         A.Uncertain := 0;
      elsif Total - Usual > Most then
         How := Hopeless;
         return;
      else
         A.Uncertain := Doubt (Total - Usual);
      end if;

      if A.Has_Begun then
         if A.Bits < Bit_Count'Last then
            A.Bits := A.Bits + 1;
         else
            A.Bits := 0;
            A.Data (A.Next) := A.Window;
            if A.Next < Content_Index'Last then
               A.Next := A.Next + 1;
            else
               How := Complete;
            end if;
         end if;
      elsif A.Window = Head and then A.Waited >= 7 then
         A.Has_Begun := True;
         A.Bits := 0;
         A.Next := Content_Index'First;
         How := Begun;
      elsif A.Waited < Waiting_Time'Last then
         A.Waited := A.Waited + 1;
      else
         How := Hopeless;
      end if;
   end Take_Bit;

   --  Eight chips, the first one in bit 7.
   procedure Take_Byte (A : in out Assembly; Data : Byte;
                        How : in out Progress)
     with No_Inline, Global => null;

   procedure Take_Byte (A : in out Assembly; Data : Byte;
                        How : in out Progress)
   is
      Rest  : Byte := Data;
      Row   : Chip_Row := A.Row;
      Chips : Chip_Count := A.Chips;
   begin
      for I in Bit_Count loop
         Row := Row * 2;
         if Rest >= 16#80# then
            Row := Row + 1;
         end if;
         Rest := Rest * 2;
         if Chips < Chip_Count'Last then
            Chips := Chips + 1;
         else
            Chips := 0;
            A.Row := Row;
            Take_Bit (A, How);
         end if;
      end loop;
      A.Row := Row;
      A.Chips := Chips;
   end Take_Byte;

   procedure Take_Piece (A    : in out Assembly;
                         Data : Piece;
                         How  : out Progress) is
   begin
      How := Incomplete;
      for B of Data loop
         Take_Byte (A, B, How);
         exit when How in Complete | Hopeless;
      end loop;
   end Take_Piece;

   function To_Packet (A : Assembly; Signal : Raw_Signal_Strength)
     return Packet
   is
      P : Packet := (1 => Head, 18 => Signal, others => 0);
   begin
      for I in Content_Index loop
         P (I) := A.Data (I);
         pragma Loop_Invariant (P (1) = Head and then P (18) = Signal);
      end loop;
      return P;
   end To_Packet;

   --  ---- Checksum ----

   function Is_Intact (P : Packet; D : Details) return Boolean is
      use type D16.Checksum;
      From : constant D16.Checksum :=
        (if Is_For_Binding (P) then 0 else D16.Checksum (D.Number));
   begin
      return P (1) = Head
        and then D16.Checksum_Of (P (2 .. 15), From)
                 = D16.Checksum (P (16)) * 256 + D16.Checksum (P (17));
   end Is_Intact;

   --  ---- Binding ----

   procedure Learn (P    : Packet;
                    S    : Bind_Signal;
                    B    : in out Binding;
                    D    : in out Details;
                    Have : in out Fragment_Set)
   is
      Start : constant Bind_Start := Bind_Part (P);
   begin
      if Bind_Id (Start) /= B.Id then         --  the first one, or another
         B.Id := Bind_Id (Start);              --  transmitter: start over
         Have := (others => False);
      end if;
      Store_Fragment (Start, B.Hops);
      Have (Fragment (Start)) := True;
      D := (Number => Receiver_Number (P (14)));
   end Learn;

   procedure To_Details (F     : Family;
                         I     : Details_Image;
                         D     : out Details;
                         Valid : out Boolean) is
   begin
      D := (Number => Receiver_Number (I (1)));
      Valid := F = Family_LR12 and then I (2) = 0;
   end To_Details;

   --  ---- In operation ----

   procedure Follow (P : Packet; D : Details; L : in out Link) is
   begin
      L.Step := Hop_Index'Mod
        (Integer (P (5) / 64) + 4 * Integer (P (6) mod 64));
   end Follow;

   procedure Take_Channels (P      : Packet;
                            D      : Details;
                            Values : in out Channel_Banks;
                            Fresh  : out Bank_Set)
   is
      type Place is range 1 .. 6;
      type Channel_Number is range 1 .. 12;

      --  1024 and 2250 both mean 1500 us.
      Zero_Is : constant Pulse := 1_226;

      --  Value: 12 bits; the highest tells which of its two channels it is.
      procedure Take (Where : Place; High, Low : Byte)
        with Pre => High < 16;

      procedure Take (Where : Place; High, Low : Byte) is
         Number : constant Channel_Number :=
           Channel_Number (Where) + (if High >= 8 then 6 else 0);
         To     : constant Bank := (if Number > 8 then Upper else Lower);
         C      : constant Channel :=
           Channel (if Number > 8 then Number - 8 else Number);
         Raw    : constant Pulse := Pulse (High mod 8) * 256 + Pulse (Low);
      begin
         if Raw = 0 then
            Values (To) (C) := No_Value;
         else
            Values (To) (C) := Zero_Is + Raw;
            Fresh (To) := True;
         end if;
      end Take;
   begin
      Fresh := (others => False);
      --  Three bytes carry a pair of channels.
      for Pair in 0 .. 2 loop
         declare
            First  : constant Byte := P (7 + 3 * Pair);
            Second : constant Byte := P (8 + 3 * Pair);
            Third  : constant Byte := P (9 + 3 * Pair);
         begin
            Take (Place (2 * Pair + 1), Second mod 16, First);
            Take (Place (2 * Pair + 2),
                  Third / 16, Third * 16 + Second / 16);
         end;
      end loop;
   end Take_Channels;

   --  ---- Telemetry ----

   procedure Make_Reply (Id     : Transmitter_Id;
                         L      : in out Link;
                         RSSI   : RSSI_dBm;
                         A1, A2 : Analogue_Value;
                         Reply  : out Telemetry_Frame;
                         Last   : out Frame_Index) is
   begin
      Reply := (others => 0);
      Last := Reply'Last;
   end Make_Reply;

end FrSky.LR12;
