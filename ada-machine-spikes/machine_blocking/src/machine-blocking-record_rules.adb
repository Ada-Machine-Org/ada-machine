--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
package body Machine.Blocking.Record_Rules
  with SPARK_Mode
is
   procedure Lemma_Never_None (T, Busy, Done : Turns) is null;

   function Update (C : Checksum; Data : Byte) return Checksum is
      R : Checksum := C xor (Checksum (Data) * 256);
   begin
      for Bit in 1 .. 8 loop
         R := (if R >= 16#8000# then (R * 2) xor 16#1021# else R * 2);
      end loop;
      return R;
   end Update;
end Machine.Blocking.Record_Rules;
