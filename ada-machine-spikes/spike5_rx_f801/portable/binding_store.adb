--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with FrSky; use FrSky;
with Machine; use Machine;
with Machine.Blocking.Record_Store;
package body Binding_Store
  with SPARK_Mode
is
   --  Image: tag, id (2), offset, hop table, the protocol's details; what a
   --  protocol does not use of these is 0.
   First_Hop    : constant := 5;
   First_Detail : constant := First_Hop + Hop_Count;
   type Image_Index is range 1 .. First_Detail + Details_Image'Length - 1;
   type Image is array (Image_Index) of Byte;

   --  Two's complement.
   function To_Byte (O : Frequency_Offset) return Byte is
     (Byte (if O < 0 then Integer (O) + 256 else Integer (O)));
   function To_Offset (B : Byte) return Frequency_Offset is
     (Frequency_Offset (if B >= 128 then Integer (B) - 256 else Integer (B)))
     with Post => To_Byte (To_Offset'Result) = B;

   --  To_Image makes an image of which this is true, and From_Image finds the
   --  values for which it is: so what comes back is what was stored. For the
   --  Details that is up to the protocol (D16_Checks tries all of D16's).
   function Is_Image_Of (I : Image; C : Binding) return Boolean is
     (I (2) = Byte (C.Id.A) and then I (3) = Byte (C.Id.B)
      and then I (4) = To_Byte (C.Offset)
      and then (for all H in Hop_Index =>
                  I (First_Hop + Image_Index'Base (H)) = Byte (C.Hops (H))))
     with Ghost;

   function To_Image (B : Protocol.Full_Binding) return Image
     with Post => Is_Image_Of (To_Image'Result, B.Common)
   is
      E : constant Details_Image := Protocol.To_Image (B.Details);
      I : Image := (others => 0);
   begin
      I (1) := To_Tag (Protocol.Family_Of (B.Details));
      I (2) := Byte (B.Common.Id.A);
      I (3) := Byte (B.Common.Id.B);
      I (4) := To_Byte (B.Common.Offset);
      for H in Hop_Index loop
         I (First_Hop + Image_Index'Base (H)) := Byte (B.Common.Hops (H));
         pragma Loop_Invariant
           (I (2) = Byte (B.Common.Id.A) and then I (3) = Byte (B.Common.Id.B)
            and then I (4) = To_Byte (B.Common.Offset)
            and then (for all G in 0 .. H =>
                        I (First_Hop + Image_Index'Base (G))
                          = Byte (B.Common.Hops (G))));
      end loop;
      for N in E'Range loop
         I (First_Detail + Image_Index'Base (N - E'First)) := E (N);
         pragma Loop_Invariant (Is_Image_Of (I, B.Common));
      end loop;
      return I;
   end To_Image;

   procedure From_Image (I     : Image;
                         B     : in out Protocol.Full_Binding;
                         Valid : out Boolean)
     with Post => (if Valid then Is_Image_Of (I, B.Common))
   is
      E : Details_Image := (others => 0);
   begin
      Valid := Is_Tag (I (1));
      if not Valid then
         return;
      end if;
      for H in Hop_Index loop
         B.Common.Hops (H) :=
           Radio_Channel (I (First_Hop + Image_Index'Base (H)));
         pragma Loop_Invariant
           (for all G in 0 .. H =>
              B.Common.Hops (G)
                = Radio_Channel (I (First_Hop + Image_Index'Base (G))));
      end loop;
      B.Common.Id := (A => FrSky.Address (I (2)), B => FrSky.Address (I (3)));
      B.Common.Offset := To_Offset (I (4));
      for N in E'Range loop
         E (N) := I (First_Detail + Image_Index'Base (N - E'First));
      end loop;
      Protocol.To_Details (To_Family (I (1)), E, B.Details, Valid);
   end From_Image;

   --  16#40#: behind the old format, and easy to find in a dump.
   package Records is new Machine.Blocking.Record_Store
     (Memory       => Memory,
      First        => 16#40#,
      Format       => 16#B1#,
      Content      => Protocol.Full_Binding,
      Image_Index  => Image_Index,
      Image        => Image,
      To_Image     => To_Image,
      From_Image   => From_Image,
      While_Saving => While_Saving);

   --  The old format, from address 0 on: the image without the details that
   --  the protocol does not use, then the sum of these bytes and 16#55#.
   procedure Load_Old_Format (B     : in out Protocol.Full_Binding;
                              Valid : out Boolean)
   is
      I    : Image := (others => 0);
      Sum  : Byte := 16#55#;
      Last : Image_Index;
      Data : Byte;
   begin
      Memory.Read (0, Data);
      Valid := Is_Tag (Data);
      if not Valid then
         return;
      end if;
      Last := First_Detail - 1
        + Image_Index'Base (Protocol.Stored_Details (To_Family (Data)));
      for N in 1 .. Last loop
         Memory.Read (Memory.Address (N - 1), I (N));
         Sum := Sum + I (N);
      end loop;
      Memory.Read (Memory.Address (Last), Data);
      Valid := Data = Sum;
      if Valid then
         From_Image (I, B, Valid);
      end if;
   end Load_Old_Format;

   procedure Load (B : out Protocol.Full_Binding; Valid : out Boolean) is
      Result : Records.Outcome;
   begin
      B := (others => <>);
      Records.Load (B, Result);
      case Result is
         when Records.Found   => Valid := True;
         when Records.None    => Load_Old_Format (B, Valid);
         when Records.Refused => Valid := False;
      end case;
   end Load;

   procedure Save (B : Protocol.Full_Binding; Stored : out Boolean) is
   begin
      Records.Save (B, Stored);
   end Save;

end Binding_Store;
