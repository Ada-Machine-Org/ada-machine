--  SPDX-License-Identifier: GPL-3.0-or-later WITH GCC-exception-3.1
--
--  Compiled with -fno-builtin: otherwise it would call itself

package body System.Memory_Length is
   use System.Memory_Types;

   ------------
   -- strlen --
   ------------

   function strlen (Str : Address) return size_t is
      Last : size_t := 0;
   begin
      loop
         declare
            Item : Character with Import, Address => Str + Address (Last);
         begin
            exit when Item = ASCII.NUL;
         end;
         Last := Last + 1;
      end loop;
      return Last;
   end strlen;

end System.Memory_Length;
