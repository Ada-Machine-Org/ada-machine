--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
package body Stepping_Clock
  with SPARK_Mode => Off
is
   Tenths : Natural := 0;
   Origin : Natural := 0;

   procedure Start_At (Phase : Natural) is
   begin
      Tenths := 1_000 + Phase;
      Origin := Tenths;
   end Start_At;

   function Now return Ticks is
   begin
      Tenths := Tenths + 1;
      return Ticks (Tenths / 10);
   end Now;

   function Elapsed return Natural is (Tenths - Origin);
end Stepping_Clock;
