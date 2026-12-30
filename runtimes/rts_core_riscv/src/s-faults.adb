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

      for I in 1 .. Word'Size / 4 loop
         System.Console.Put
           (Digit (Digit'First + Natural (Rest / 2 ** (Word'Size - 4))));
         Rest := Rest * 16;
      end loop;
   end Put;

   ------------
   -- Handle --
   ------------

   procedure Handle (Cause, PC, Value, RA : Word) is
   begin
      if System.Console.Has_Output then
         Put (ASCII.LF & "fault ", Cause);
         Put (" pc ", PC);
         Put (" value ", Value);
         Put (" ra ", RA);
         System.Console.Put (ASCII.LF);
      end if;

      System.Machine_Reset.Stop;
   end Handle;

   ---------------
   -- Stop_With --
   ---------------

   procedure Stop_With (Message : String) is
   begin
      if System.Console.Has_Output then
         for C of Message loop
            System.Console.Put (C);
         end loop;

         System.Console.Put (ASCII.LF);
      end if;

      System.Machine_Reset.Stop;
   end Stop_With;

end System.Faults;
