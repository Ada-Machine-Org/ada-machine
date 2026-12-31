--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with ATmega328P.Timer1; use ATmega328P.Timer1;
package body Hang_Test
  with SPARK_Mode
is
   Counting : Boolean := False;
   Since    : Ticks := 0;

   procedure Values_Arrived is
      T : constant Ticks := Now;
   begin
      if not Counting then
         Counting := True;
         Since := T;
      elsif T - Since >= After_Ms * Ticks_Per_Ms then
         loop
            null;
         end loop;
      end if;
   end Values_Arrived;
end Hang_Test;
