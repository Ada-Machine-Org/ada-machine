--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
package body Machine.Blocking.Record_Rules
  with SPARK_Mode
is
   procedure Lemma_Never_None (T, Busy, Done : Turns) is null;

   --  The eight steps, one for each bit, taken together: T is what the upper
   --  byte has become after them, and where the polynomial's ones were added.
   function Update (C : Checksum; Data : Byte) return Checksum is
      Upper : constant Byte := Byte (C / 256) xor Data;
      T     : constant Checksum := Checksum (Upper xor (Upper / 16));
   begin
      return (C * 256) xor (T * 4_096) xor (T * 32) xor T;
   end Update;
end Machine.Blocking.Record_Rules;
