--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
package body FrSky.Auto
  with SPARK_Mode
is

   procedure Take_Piece (A    : in out Assembly;
                         Data : Piece;
                         How  : out Progress) is
   begin
      How := Hopeless;
   end Take_Piece;

   procedure Learn (P    : Packet;
                    S    : Bind_Signal;
                    B    : in out Binding;
                    D    : in out Details;
                    Have : in out Fragment_Set)
   is
      Nothing : D8.Details := (null record);
   begin
      case S is
         when D8_Any =>
            D8.Learn (P (D8.Packet_Index), D8.D8_Any, B, Nothing, Have);
         when D16_Signal =>
            D16.Learn (P, To_D16 (S), B, D.As_D16, Have);
      end case;
   end Learn;

   procedure To_Details (F     : Family;
                         I     : Details_Image;
                         D     : out Details;
                         Valid : out Boolean) is
   begin
      D := (Speaks => F, As_D16 => <>);
      case F is
         when Family_D8  => Valid := True;
         when Family_D16 => D16.To_Details (F, I, D.As_D16, Valid);
      end case;
   end To_Details;

   procedure Follow (P : Packet; D : Details; L : in out Link) is
   begin
      L.Speaks := D.Speaks;
      case D.Speaks is
         when Family_D8  =>
            D8.Follow (P (D8.Packet_Index), (null record), L.As_D8);
         when Family_D16 =>
            D16.Follow (P, D.As_D16, L.As_D16);
      end case;
   end Follow;

   procedure Next_Slot (L : in out Link) is
   begin
      case L.Speaks is
         when Family_D8  => D8.Next_Slot (L.As_D8);
         when Family_D16 => D16.Next_Slot (L.As_D16);
      end case;
   end Next_Slot;

   procedure Take_Channels (P      : Packet;
                            D      : Details;
                            Values : in out Channel_Banks;
                            Fresh  : out Bank_Set) is
   begin
      case D.Speaks is
         when Family_D8  =>
            D8.Take_Channels
              (P (D8.Packet_Index), (null record), Values, Fresh);
         when Family_D16 =>
            D16.Take_Channels (P, D.As_D16, Values, Fresh);
      end case;
   end Take_Channels;

   procedure Take_Failsafe (P     : Packet;
                            D     : Details;
                            Found : in out Failsafe.Collections;
                            Fresh : in out Bank_Set) is
   begin
      if D.Speaks = Family_D16 then
         D16.Take_Failsafe (P, D.As_D16, Found, Fresh);
      end if;
   end Take_Failsafe;

   procedure Make_Reply (Id     : Transmitter_Id;
                         L      : in out Link;
                         RSSI   : RSSI_dBm;
                         A1, A2 : Analogue_Value;
                         Reply  : out Telemetry_Frame;
                         Last   : out Frame_Index) is
   begin
      Reply := (others => 0);
      case L.Speaks is
         when Family_D8  =>
            D8.Make_Reply (Id, L.As_D8, RSSI, A1, A2, Reply, Last);
         when Family_D16 =>
            D16.Make_Reply
              (Id, L.As_D16, RSSI, A1, A2, Reply (D16.Frame_Index), Last);
      end case;
   end Make_Reply;

end FrSky.Auto;
