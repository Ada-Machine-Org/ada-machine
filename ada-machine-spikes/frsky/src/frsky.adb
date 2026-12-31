--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
package body FrSky
  with SPARK_Mode
is

   procedure Store_Fragment (S : Bind_Start; Hops : in out Hop_Table) is
      First : constant Natural := Natural (S (6));
   begin
      for I in 0 .. 4 loop
         --  The last fragment has three entries more than the table.
         if First + I < Hop_Count then
            Hops (Hop_Index (First + I)) := Radio_Channel (S (7 + I));
         end if;
      end loop;
   end Store_Fragment;

end FrSky;
