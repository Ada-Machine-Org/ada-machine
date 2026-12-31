--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with Interfaces; use Interfaces;
package body Radio_Report
  with SPARK_Mode
is

   function First_Failure (Results : Outcomes) return Check is
   begin
      for C in Check'First .. Check'Pred (Check'Last) loop
         if Results (C) = Failed then
            return C;
         end if;
         pragma Loop_Invariant
           (for all D in Check'First .. C => Results (D) /= Failed);
      end loop;
      return Check'Last;
   end First_Failure;

   Mark        : constant Byte_Array (1 .. 4) :=
     (Character'Pos ('C'), Character'Pos ('C'),
      Character'Pos ('2'), Character'Pos ('5'));
   Format_At   : constant := 5;
   Size_At     : constant := 6;
   Run_At      : constant := 7;               --  and 8
   Checksum_At : constant := Image_Size - 1;  --  and Image_Size

   --  CRC-16, polynomial 16#1021#, start 16#FFFF#, of all before it
   function Checksum (I : Image) return Unsigned_16 is
      C : Unsigned_16 := 16#FFFF#;
   begin
      for N in 1 .. Checksum_At - 1 loop
         C := C xor Shift_Left (Unsigned_16 (I (N)), 8);
         for Bit in 1 .. 8 loop
            C := (if (C and 16#8000#) /= 0
                  then Shift_Left (C, 1) xor 16#1021#
                  else Shift_Left (C, 1));
         end loop;
      end loop;
      return C;
   end Checksum;

   function High (V : Unsigned_16) return Byte is (Byte (Shift_Right (V, 8)));
   function Low  (V : Unsigned_16) return Byte is (Byte (V and 16#FF#));

   function Is_Valid (I : Image) return Boolean is
     (I (1 .. 4) = Mark
      and then I (Format_At) = Format
      and then I (Size_At) = Image_Size
      and then I (Checksum_At) = High (Checksum (I))
      and then I (Checksum_At + 1) = Low (Checksum (I)));

   function Run_Of (I : Image) return Run_Number is
      V : constant Unsigned_16 :=
        Shift_Left (Unsigned_16 (I (Run_At)), 8)
        or Unsigned_16 (I (Run_At + 1));
   begin
      return (if V = 0 then 1 else Run_Number (V));
   end Run_Of;

   function Encode (R : Report; Run : Run_Number) return Image is
      I    : Image := (others => 0);
      Last : Natural range 0 .. Image_Size := 0;

      --  What does not fit is left out; host_test checks that all does.
      procedure Put (B : Byte)
        with Global => (In_Out => (I, Last))
      is
      begin
         if Last < Checksum_At - 1 then
            Last := Last + 1;
            I (Last) := B;
         end if;
      end Put;

      procedure Put (V : Raw)
        with Global => (In_Out => (I, Last)) is
      begin
         Put (Byte (V));
      end Put;

      procedure Put (N : Count)
        with Global => (In_Out => (I, Last)) is
      begin
         Put (High (Unsigned_16 (N)));
         Put (Low (Unsigned_16 (N)));
      end Put;

      procedure Put (S : Strength)
        with Global => (In_Out => (I, Last)) is
      begin
         Put (Byte'Mod (S));
      end Put;

      Sum : Unsigned_16;
   begin
      for B of Mark loop
         Put (B);
      end loop;
      Put (Format);
      Put (Byte'(Image_Size));
      Put (Count (Run));

      for O of R.Results loop
         Put (Byte (Outcome'Pos (O)));
      end loop;
      Put (Byte (SO_Finding'Pos (R.SO)));
      Put (R.Rounds);
      Put (R.Status_Errors);
      Put (R.Part_Errors);
      Put (R.Version_Errors);
      Put (R.Status_Byte);
      Put (R.Part);
      Put (R.Version);

      for V of R.Registers loop
         Put (V);
      end loop;
      Put (R.Reset_Errors);
      Put (R.Written);
      Put (R.Write_Errors);
      Put (R.Wrong_Bits);
      Put (R.Table_Errors);
      Put (R.Fill_Full);
      Put (R.Fill_Empty);

      Put (R.Toggles);
      Put (R.Low_Errors);
      Put (R.High_Errors);

      Put (R.Ticks_Per_Ms);
      Put (R.Start_Ticks);
      Put (R.Clock_Periods);
      Put (R.Clock_Ticks);

      for P of R.Points loop
         Put (P.Channel);
         Put (P.FSCAL3);
         Put (P.FSCAL2);
         Put (P.FSCAL1);
         Put (P.State);
         Put (P.VCO);
      end loop;
      Put (R.Lock_Errors);
      Put (R.State_Errors);
      Put (R.Detector_High);

      Put (R.Samples);
      Put (R.Not_Receiving);
      for S of R.Band loop
         Put (S.Least);
         Put (S.Average);
         Put (S.Most);
      end loop;

      Sum := Checksum (I);
      I (Checksum_At) := High (Sum);
      I (Checksum_At + 1) := Low (Sum);
      return I;
   end Encode;

end Radio_Report;
