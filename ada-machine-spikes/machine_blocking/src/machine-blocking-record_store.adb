--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
package body Machine.Blocking.Record_Store
  with SPARK_Mode
is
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

   --  Does not wait for the memory to get ready, neither before nor after.
   procedure Write (To : Memory.Address; Data : Byte) is
      Old : Byte;
   begin
      Memory.Read (To, Old);
      if Old /= Data then
         Memory.Start_Write (To, Data);
      end if;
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

   procedure Begin_Save (W : out Saving; C : Content) is
      I : constant Image := To_Image (C);
      T : Turn_Or_None;
   begin
      W := (others => <>);
      Find (W.To, W.Data, T);
      if T = No_Turn or else not Holds (W.Data, I) then
         W.To := Other (W.To);
         Fill (W.Data, Next (T), I);
         W.State := Busy;
      end if;
   end Begin_Save;

   procedure Step (W : in out Saving) is
      Ready   : Boolean;
      O       : Offset;
      Written : Copy;
      T       : Turn_Or_None;
   begin
      if W.State /= Busy then
         return;
      end if;
      Ready := Memory.Is_Ready;
      if not Ready then
         return;
      end if;
      if W.Next <= Place_Size then
         O := (if W.Next < Place_Size then W.Next else Turn_At);
         Write (Start_Of (W.To) + O,
                (if W.Next = 0 then Byte (No_Turn) else Byte_At (W.Data, O)));
         W.Next := W.Next + 1;
      else
         Read_Copy (W.To, Written, T);
         W.State := (if T /= No_Turn and then Written = W.Data then Stored
                     else Failed);
      end if;
   end Step;

   procedure Save (C : Content; Stored : out Boolean) is
      W : Saving;
   begin
      Begin_Save (W, C);
      while W.State = Busy loop
         Wait_Until_Ready;
         Step (W);
         While_Saving;
      end loop;
      Stored := W.State = Record_Store.Stored;
   end Save;

end Machine.Blocking.Record_Store;
