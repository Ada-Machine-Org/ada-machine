--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with ATmega328P.EEPROM;
with Machine; use Machine;
package body Binding_Store
  with SPARK_Mode
is
   use ATmega328P, ATmega328P.EEPROM, FrSky_D8;

   --  Image: tag, id (2), offset, hop table, checksum.
   Tag        : constant Byte := 16#D8#;
   First_Hop  : constant := 5;
   Image_Size : constant := First_Hop + Hop_Count;
   subtype Image is Byte_Array (1 .. Image_Size);

   --  Not 0 for an empty image, and not 16#FF# for an erased EEPROM.
   function Checksum (I : Image) return Byte is
      Sum : Byte := 16#55#;
   begin
      for N in 1 .. Image_Size - 1 loop
         Sum := Sum + I (N);
      end loop;
      return Sum;
   end Checksum;

   procedure Wait_Until_Ready is
      Ready : Boolean := Is_Ready;
   begin
      while not Ready loop
         Ready := Is_Ready;
      end loop;
   end Wait_Until_Ready;

   procedure Load (B : out Binding; Valid : out Boolean) is
      I : Image := (others => 0);
   begin
      B := (others => <>);
      Wait_Until_Ready;
      for N in I'Range loop
         Read (EEPROM.Address (N - 1), I (N));
      end loop;
      Valid := I (1) = Tag and then I (Image_Size) = Checksum (I);
      if Valid then
         B.Id := (A => FrSky_D8.Address (I (2)),
                  B => FrSky_D8.Address (I (3)));
         B.Offset := Frequency_Offset
           (if I (4) >= 128 then Integer (I (4)) - 256 else Integer (I (4)));
         for H in Hop_Index loop
            B.Hops (H) := Radio_Channel (I (First_Hop + Natural (H)));
         end loop;
      end if;
   end Load;

   procedure Save (B : Binding) is
      I   : Image := (others => 0);
      Old : Byte;
   begin
      I (1) := Tag;
      I (2) := Byte (B.Id.A);
      I (3) := Byte (B.Id.B);
      I (4) := Byte'Mod (B.Offset);
      for H in Hop_Index loop
         I (First_Hop + Natural (H)) := Byte (B.Hops (H));
      end loop;
      I (Image_Size) := Checksum (I);
      for N in I'Range loop
         Wait_Until_Ready;
         Read (EEPROM.Address (N - 1), Old);
         if Old /= I (N) then
            Start_Write (EEPROM.Address (N - 1), I (N));
         end if;
      end loop;
      Wait_Until_Ready;
   end Save;

end Binding_Store;
