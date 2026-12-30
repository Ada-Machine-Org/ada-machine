--  SPDX-License-Identifier: GPL-3.0-or-later WITH GCC-exception-3.1
with System.Console;
with System.Machine_Reset;

package body System.Faults is

   procedure Put (Text : String; Value : Word);
   --  Writes Text and Value in hexadecimal

   ---------
   -- Put --
   ---------

   procedure Put (Text : String; Value : Word) is
      Digit : constant String := "0123456789abcdef";
      Rest  : Word := Value;
   begin
      for C of Text loop
         System.Console.Put (C);
      end loop;

      for I in 1 .. 8 loop
         System.Console.Put (Digit (Digit'First + Natural (Rest / 2 ** 28)));
         Rest := Rest * 16;
      end loop;
   end Put;

   ------------
   -- Handle --
   ------------

   procedure Handle (Vector, Cause, PC, Address, PS, LR : Word) is
   begin
      if System.Console.Has_Output then
         Put (ASCII.LF & "fault ", Vector);
         Put (" cause ", Cause);
         Put (" pc ", PC);
         Put (" address ", Address);
         Put (" ps ", PS);

         --  With the windowed ABI, the upper two bits of a return address are
         --  the size of the call. All code is at 16#4...#.

         Put (" lr ", (if LR = 0 then 0
                       else (LR and 16#3FFF_FFFF#) or 16#4000_0000#));
         System.Console.Put (ASCII.LF);
      end if;

      System.Machine_Reset.Stop;
   end Handle;

end System.Faults;
