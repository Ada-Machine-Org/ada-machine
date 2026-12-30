--  SPDX-License-Identifier: GPL-3.0-or-later WITH GCC-exception-3.1
with System.Console;
with System.Machine_Reset;
with System.Storage_Elements; use System.Storage_Elements;

package body System.Faults is

   CFSR : Word
     with Volatile, Import, Address => To_Address (16#E000_ED28#);
   --  Configurable Fault Status Register; reads as zero on Armv6-M

   Stack_Overflow : constant := 2 ** 20;
   --  A stack limit register was hit; Armv8-M only, reserved before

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

   procedure Handle (Exception_Number, PC, LR : Word) is
   begin
      if System.Console.Has_Output then
         Put (ASCII.LF & "fault ", Exception_Number);
         Put (" pc ", PC);
         Put (" lr ", LR);
         Put (" status ", CFSR);

         if (CFSR / Stack_Overflow) mod 2 = 1 then
            for C of String'(" stack overflow") loop
               System.Console.Put (C);
            end loop;
         end if;

         System.Console.Put (ASCII.LF);
      end if;

      System.Machine_Reset.Stop;
   end Handle;

end System.Faults;
