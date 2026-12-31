--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
package body Report_Store
  with SPARK_Mode
is
   use Radio_Report;
   use type Machine.Byte;

   procedure Wait_Until_Ready is
      Ready : Boolean := Is_Ready;
   begin
      while not Ready loop
         Ready := Is_Ready;
      end loop;
   end Wait_Until_Ready;

   procedure Save (R : Report) is
      I   : Image := (others => 0);
      Old : Machine.Byte;
      Run : Run_Number := 1;
   begin
      Wait_Until_Ready;
      for N in I'Range loop
         Read (Address (N - 1), I (N));
      end loop;
      if Is_Valid (I) then
         Run := Run_Of (I);
         if Run < Run_Number'Last then
            Run := Run + 1;
         end if;
      end if;
      I := Encode (R, Run);
      for N in I'Range loop
         Wait_Until_Ready;
         Read (Address (N - 1), Old);
         if Old /= I (N) then
            Start_Write (Address (N - 1), I (N));
         end if;
      end loop;
      Wait_Until_Ready;
   end Save;

end Report_Store;
