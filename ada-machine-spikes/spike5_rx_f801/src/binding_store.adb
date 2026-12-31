--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with ATmega328P.EEPROM;
with FrSky; use FrSky;
with Machine; use Machine;
package body Binding_Store
  with SPARK_Mode
is
   use ATmega328P, ATmega328P.EEPROM;

   --  Image: tag, id (2), offset, hop table, the protocol's details (0 to 2),
   --  checksum.
   First_Hop   : constant := 5;
   First_Extra : constant := First_Hop + Hop_Count;
   subtype Image_Size is Positive
     range First_Extra .. First_Extra + Details_Image'Length;
   subtype Image is Byte_Array (1 .. Image_Size'Last);

   function Size_For (F : Family) return Image_Size is
     (First_Extra + Natural (Protocol.Stored_Details (F)));

   --  Not 0 for an empty image, and not 16#FF# for an erased EEPROM.
   function Checksum (I : Image; Size : Image_Size) return Byte is
      Sum : Byte := 16#55#;
   begin
      for N in 1 .. Size - 1 loop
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

   procedure Load (B : out Protocol.Full_Binding; Valid : out Boolean) is
      I    : Image := (others => 0);
      E    : Details_Image := (others => 0);
      F    : Family;
      Size : Image_Size;
   begin
      B := (others => <>);
      Wait_Until_Ready;
      for N in I'Range loop
         Read (EEPROM.Address (N - 1), I (N));
      end loop;
      Valid := Is_Tag (I (1));
      if not Valid then
         return;
      end if;
      F := To_Family (I (1));
      Size := Size_For (F);
      Valid := I (Size) = Checksum (I, Size);
      if Valid then
         B.Common.Id := (A => FrSky.Address (I (2)),
                         B => FrSky.Address (I (3)));
         B.Common.Offset := Frequency_Offset
           (if I (4) >= 128 then Integer (I (4)) - 256 else Integer (I (4)));
         for H in Hop_Index loop
            B.Common.Hops (H) :=
              Radio_Channel (I (First_Hop + Natural (H)));
         end loop;
         for N in 1 .. Size - First_Extra loop
            E (N) := I (First_Extra + N - 1);
         end loop;
         Protocol.To_Details (F, E, B.Details, Valid);
      end if;
   end Load;

   procedure Save (B : Protocol.Full_Binding) is
      E    : constant Details_Image := Protocol.To_Image (B.Details);
      F    : constant Family := Protocol.Family_Of (B.Details);
      Size : constant Image_Size := Size_For (F);
      I    : Image := (others => 0);
      Old  : Byte;
   begin
      I (1) := To_Tag (F);
      I (2) := Byte (B.Common.Id.A);
      I (3) := Byte (B.Common.Id.B);
      I (4) := Byte'Mod (B.Common.Offset);
      for H in Hop_Index loop
         I (First_Hop + Natural (H)) := Byte (B.Common.Hops (H));
      end loop;
      for N in 1 .. Size - First_Extra loop
         I (First_Extra + N - 1) := E (N);
      end loop;
      I (Size) := Checksum (I, Size);
      for N in 1 .. Size loop
         Wait_Until_Ready;
         Read (EEPROM.Address (N - 1), Old);
         if Old /= I (N) then
            Start_Write (EEPROM.Address (N - 1), I (N));
         end if;
         While_Saving;
      end loop;
      Wait_Until_Ready;
   end Save;

end Binding_Store;
