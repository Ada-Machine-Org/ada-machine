--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
package body Machine.Blocking.Record_Store
  with SPARK_Mode
is
   use Machine.Blocking.Record_Rules;

   --  Bytes of a place, counted from its first.
   Turn_At     : constant Memory.Address := 0;
   Format_At   : constant Memory.Address := 1;
   Image_At    : constant Memory.Address := 2;
   Checksum_At : constant Memory.Address := Place_Size - 2;
   subtype Offset is Memory.Address range 0 .. Place_Size - 1;
   subtype Checked_Offset is Offset range 0 .. Checksum_At - 1;

   type Checked_Bytes is array (Checked_Offset) of Byte;
   type Copy is record
      Checked : Checked_Bytes;
      Sum     : Checksum;
   end record;

   function Offset_Of (N : Image_Index) return Checked_Offset is
     (Image_At + Memory.Address
        (Image_Index'Pos (N) - Image_Index'Pos (Image_Index'First)));

   function Byte_At (S : Copy; O : Offset) return Byte is
     (if O < Checksum_At then S.Checked (O)
      elsif O = Checksum_At then Byte (S.Sum / 256)
      else Byte (S.Sum mod 256));

   --  Global keeps GNATprove from inlining it. A sum is one value then, and
   --  not a loop to go through anew.
   function Sum_Of (C : Checked_Bytes) return Checksum
     with Global => null
   is
      R : Checksum := Start;
   begin
      for O in C'Range loop
         R := Update (R, C (O));
      end loop;
      return R;
   end Sum_Of;

   --  No_Turn unless the copy is one of an intact record.
   function Turn_Of (S : Copy) return Turn_Or_None is
     (if S.Checked (Turn_At) in Byte (Turn'First) .. Byte (Turn'Last)
        and then S.Checked (Format_At) = Format
        and then S.Sum = Sum_Of (S.Checked)
      then Turn_Or_None (S.Checked (Turn_At))
      else No_Turn);

   function Holds (S : Copy; I : Image) return Boolean is
     (for all N in Image_Index => S.Checked (Offset_Of (N)) = I (N));

   --  What Save writes is what Load accepts, with the same image.
   procedure Fill (S : out Copy; T : Turn; I : Image)
     with Post => Turn_Of (S) = T and then Holds (S, I)
   is
   begin
      S := (Checked => (others => 0), Sum => 0);
      S.Checked (Turn_At) := Byte (T);
      S.Checked (Format_At) := Format;
      for N in Image_Index loop
         S.Checked (Offset_Of (N)) := I (N);
         pragma Loop_Invariant
           (S.Checked (Turn_At) = Byte (T)
            and then S.Checked (Format_At) = Format
            and then (for all M in Image_Index'First .. N =>
                        S.Checked (Offset_Of (M)) = I (M)));
      end loop;
      S.Sum := Sum_Of (S.Checked);
   end Fill;

   ----------------
   -- The memory --
   ----------------

   function Start_Of (P : Place) return Memory.Address is
     (if P = A then First else First + Place_Size);

   procedure Wait_Until_Ready is
      Ready : Boolean := Memory.Is_Ready;
   begin
      while not Ready loop
         Ready := Memory.Is_Ready;
      end loop;
   end Wait_Until_Ready;

   procedure Read_Copy (P : Place; S : out Copy; T : out Turn_Or_None)
     with Post => T = Turn_Of (S)
   is
      High, Low : Byte;
   begin
      S := (Checked => (others => 0), Sum => 0);
      for O in Checked_Offset loop
         Memory.Read (Start_Of (P) + O, S.Checked (O));
      end loop;
      Memory.Read (Start_Of (P) + Checksum_At, High);
      Memory.Read (Start_Of (P) + Checksum_At + 1, Low);
      S.Sum := Checksum (High) * 256 + Checksum (Low);
      T := Turn_Of (S);
   end Read_Copy;

   procedure Write (To : Memory.Address; Data : Byte) is
      Old : Byte;
   begin
      Memory.Read (To, Old);
      if Old /= Data then
         Memory.Start_Write (To, Data);
         Wait_Until_Ready;
      end if;
      While_Saving;
   end Write;

   --  The place with the newest record and a copy of it; T is No_Turn if
   --  there is none.
   procedure Find (P : out Place; S : out Copy; T : out Turn_Or_None)
     with Post => T = Turn_Of (S)
   is
      Seen : Turns := (others => No_Turn);
   begin
      Wait_Until_Ready;
      Read_Copy (B, S, Seen (B));
      Read_Copy (A, S, Seen (A));
      P := Newest (Seen);
      Read_Copy (P, S, T);
   end Find;

   procedure Load (C : in out Content; Result : out Outcome) is
      P     : Place;
      S     : Copy;
      T     : Turn_Or_None;
      I     : Image := (others => 0);
      Valid : Boolean;
   begin
      Find (P, S, T);
      if T = No_Turn then
         Result := None;
         return;
      end if;
      for N in Image_Index loop
         I (N) := S.Checked (Offset_Of (N));
      end loop;
      From_Image (I, C, Valid);
      Result := (if Valid then Found else Refused);
   end Load;

   procedure Save (C : Content; Stored : out Boolean) is
      I : constant Image := To_Image (C);
      P : Place;
      S : Copy;
      T : Turn_Or_None;
      R : Turn_Or_None;
   begin
      Find (P, S, T);
      if T /= No_Turn and then Holds (S, I) then
         Stored := True;
         return;
      end if;

      P := Other (P);
      T := Next (T);
      Fill (S, T, I);
      Write (Start_Of (P), Byte (No_Turn));
      for O in Offset range 1 .. Offset'Last loop
         Write (Start_Of (P) + O, Byte_At (S, O));
      end loop;
      Write (Start_Of (P), Byte (T));

      Read_Copy (P, S, R);
      Stored := R = T and then Holds (S, I);
   end Save;

end Machine.Blocking.Record_Store;
