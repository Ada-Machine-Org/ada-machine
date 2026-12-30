with Ada.Text_IO; use Ada.Text_IO;

package body Checks is

   Count, Bad : Natural := 0;

   -----------
   -- Check --
   -----------

   procedure Check (Good : Boolean; Name : String) is
   begin
      Count := Count + 1;
      Put (if Good then "ok     " else "FAILED ");
      Put_Line (Name);
      if not Good then
         Bad := Bad + 1;
      end if;
   end Check;

   ------------
   -- Finish --
   ------------

   procedure Finish is
   begin
      if Bad = 0 then
         Put ("DONE");
         Put (Count'Image);
         Put_Line (" checks");
      else
         Put ("FAILED");
         Put (Bad'Image);
         Put_Line (" checks");
      end if;
   end Finish;

end Checks;
