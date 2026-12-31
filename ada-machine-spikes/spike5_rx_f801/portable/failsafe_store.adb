--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with FrSky; use FrSky;
with Machine; use Machine;
with Machine.Blocking.Record_Store;
package body Failsafe_Store
  with SPARK_Mode,
       Refined_State => (Pending => (Wanted, Is_Wanted, Going_On, Rest))
is
   use FrSky.Failsafe;

   --  Whose: tag, id (2), the protocol's details (2). Tag 0 is nobody's.
   subtype Owner is Byte_Array (1 .. 5);
   type Content is record
      Whose : Owner         := (others => 0);
      What  : Setting_Banks := (others => All_Off);
   end record;

   --  Image: the owner, then two bytes for each setting, the high one first.
   First_Setting : constant := 6;
   type Image_Index is range 1 .. First_Setting - 1 + 2 * 16;
   type Image is array (Image_Index) of Byte;

   function Index_Of (B : Bank; C : Channel) return Image_Index is
     (First_Setting + (if B = Upper then 16 else 0)
      + 2 * Image_Index'Base (C - 1))
     with Post => Index_Of'Result < Image_Index'Last;

   function To_Image (C : Content) return Image
     with Global => null;
   procedure From_Image (I     : Image;
                         C     : in out Content;
                         Valid : out Boolean)
     with Global => null;

   --  The binding's records end at 16#B1#.
   package Records is new Machine.Blocking.Record_Store
     (Memory       => Memory,
      First        => 16#C0#,
      Format       => 16#F5#,
      Content      => Content,
      Image_Index  => Image_Index,
      Image        => Image,
      To_Image     => To_Image,
      From_Image   => From_Image,
      While_Saving => While_Saving);
   use type Records.Outcome, Records.Progress;

   Wanted    : Content;
   Is_Wanted : Boolean := False;             --  and not begun yet
   Going_On  : Records.Saving;
   subtype Pause_Count is Natural range 0 .. Pause;
   Rest      : Pause_Count := 0;

   function Owner_Of (B : Protocol.Full_Binding) return Owner is
      E : constant Details_Image := Protocol.To_Image (B.Details);
   begin
      return (To_Tag (Protocol.Family_Of (B.Details)),
              Byte (B.Common.Id.A), Byte (B.Common.Id.B), E (1), E (2));
   end Owner_Of;

   function To_Image (C : Content) return Image is
      I : Image := (others => 0);
   begin
      for N in Owner'Range loop
         I (Image_Index (N)) := C.Whose (N);
      end loop;
      for B in Bank loop
         for Ch in Channel loop
            I (Index_Of (B, Ch)) := Byte (C.What (B) (Ch) / 256);
            I (Index_Of (B, Ch) + 1) := Byte (C.What (B) (Ch) mod 256);
         end loop;
      end loop;
      return I;
   end To_Image;

   procedure From_Image (I     : Image;
                         C     : in out Content;
                         Valid : out Boolean)
   is
      High, Low : Byte;
      Value     : Pulse;
   begin
      Valid := True;
      for N in Owner'Range loop
         C.Whose (N) := I (Image_Index (N));
      end loop;
      for B in Bank loop
         for Ch in Channel loop
            High := I (Index_Of (B, Ch));
            Low := I (Index_Of (B, Ch) + 1);
            Value := Pulse (High mod 16) * 256 + Pulse (Low);
            if High < 16 and then Value in Setting then
               C.What (B) (Ch) := Value;
            else
               Valid := False;
            end if;
         end loop;
      end loop;
   end From_Image;

   procedure Load (B : Protocol.Full_Binding;
                   S : out FrSky.Failsafe.Setting_Banks)
   is
      C      : Content;
      Result : Records.Outcome;
   begin
      Records.Load (C, Result);
      S := (if Result = Records.Found and then C.Whose = Owner_Of (B)
            then C.What else (others => All_Off));
   end Load;

   procedure Clear is
      C       : Content;
      Result  : Records.Outcome;
      Ignored : Boolean;
      Nothing : Records.Saving;
   begin
      Is_Wanted := False;
      Going_On := Nothing;
      Records.Load (C, Result);
      if Result /= Records.None then
         --  If this fails, what is left there has its owner's name on it.
         Records.Save ((others => <>), Ignored);
      end if;
   end Clear;

   procedure Keep (B : Protocol.Full_Binding;
                   S : FrSky.Failsafe.Setting_Banks) is
   begin
      Wanted := (Whose => Owner_Of (B), What => S);
      Is_Wanted := True;
   end Keep;

   procedure Step is
   begin
      if Rest > 0 then
         Rest := Rest - 1;
      end if;
      if Records.State_Of (Going_On) = Records.Busy then
         Records.Step (Going_On);
      elsif Is_Wanted and then Rest = 0 then
         Records.Begin_Save (Going_On, Wanted);
         Is_Wanted := False;
         Rest := Pause;
      end if;
   end Step;
end Failsafe_Store;
