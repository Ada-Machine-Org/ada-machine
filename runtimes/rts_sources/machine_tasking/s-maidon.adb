--  SPDX-License-Identifier: GPL-3.0-or-later WITH GCC-exception-3.1
with System.BB.Threads;

package body System.Main_Done is

   procedure Wait is
   begin
      loop
         System.BB.Threads.Sleep;
      end loop;
   end Wait;

end System.Main_Done;
