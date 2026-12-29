--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
package body FrSky_D8
  with SPARK_Mode
is

   procedure Store_Fragment (P : Packet; Hops : in out Hop_Table) is
      First : constant Natural := Natural (P (6));
   begin
      for I in 0 .. 4 loop
         --  The last fragment has three entries more than the table.
         if First + I < Hop_Count then
            Hops (Hop_Index (First + I)) := Radio_Channel (P (7 + I));
         end if;
      end loop;
   end Store_Fragment;

   function Raw_Values (P : Packet) return Raw_Channels is
      --  Two groups of four channels: four low bytes, then two bytes with
      --  the upper halves, first channel of a pair in the low nibble.
      function Pair_Low (Low, High : Byte) return Pulse is
        (Pulse (Low) + Pulse (High mod 16) * 256);
      function Pair_High (Low, High : Byte) return Pulse is
        (Pulse (Low) + Pulse (High / 16) * 256);
   begin
      return
        (1 => Pair_Low  (P (7),  P (11)),
         2 => Pair_High (P (8),  P (11)),
         3 => Pair_Low  (P (9),  P (12)),
         4 => Pair_High (P (10), P (12)),
         5 => Pair_Low  (P (13), P (17)),
         6 => Pair_High (P (14), P (17)),
         7 => Pair_Low  (P (15), P (18)),
         8 => Pair_High (P (16), P (18)));
   end Raw_Values;

   procedure Decode (P : Packet; Values : out Channels; Valid : out Boolean)
   is
      Raw : constant Raw_Channels := Raw_Values (P);
   begin
      Values := Centred;
      Valid  := (for all V of Raw => V in Servo_Pulse);
      if Valid then
         for C in Channel loop
            Values (C) := Raw (C);
         end loop;
      end if;
   end Decode;

   function Telemetry (Id     : Transmitter_Id;
                       A1, A2 : Analogue_Value;
                       RSSI   : RSSI_dBm;
                       Echo   : Telemetry_Counter) return Telemetry_Frame is
     (1      => Telemetry_Frame'Length - 1,
      2      => Byte (Id.A),
      3      => Byte (Id.B),
      4      => Byte (A1),
      5      => Byte (A2),
      6      => Byte'Mod (RSSI),               --  two's complement
      7      => 0,                             --  bytes of hub data
      8      => Byte (Echo),
      others => 0);

end FrSky_D8;
