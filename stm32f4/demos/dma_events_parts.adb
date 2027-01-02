--  SPDX-License-Identifier: Apache-2.0
--
package body DMA_Events_Parts
  with SPARK_Mode
is

   ----------
   -- Work --
   ----------

   protected body Work is

      procedure Count is
      begin
         N := (if N < Natural'Last then N + 1 else 0);
      end Count;

      function Rounds return Natural
      is (N);

   end Work;

   -----------
   -- Other --
   -----------

   task body Other is
   begin
      loop
         Work.Count;
      end loop;
   end Other;

end DMA_Events_Parts;
