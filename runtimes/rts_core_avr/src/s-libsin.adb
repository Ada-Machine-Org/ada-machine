--  SPDX-License-Identifier: GPL-3.0-or-later WITH GCC-exception-3.1

package body System.Libm_Single is

   function Log_1 (X : Float) return Float;
   --  Log (1.0 + X) without the loss of digits for a small X

   Large : constant := 2.0 ** 12;
   --  Above it, 1.0 does not matter next to the square

   Ln_2 : constant := 0.69314_71805_59945_30942;

   -----------
   -- Log_1 --
   -----------

   function Log_1 (X : Float) return Float is
      Sum : constant Float := 1.0 + X;
   begin
      return (if Sum = 1.0 then X
              else Log (Sum) * (X / (Sum - 1.0)));
   end Log_1;

   -----------
   -- Acosh --
   -----------

   function Acosh (X : Float) return Float is
      T : constant Float := X - 1.0;
   begin
      return (if X > Large then Log (X) + Ln_2
              else Log_1 (T + Sqrt (2.0 * T + T * T)));
   end Acosh;

   -----------
   -- Asinh --
   -----------

   function Asinh (X : Float) return Float is
      Y      : constant Float := abs X;
      Result : constant Float :=
        (if Y > Large then Log (Y) + Ln_2
         else Log_1 (Y + Y * Y / (1.0 + Sqrt (Y * Y + 1.0))));
   begin
      return Float'Copy_Sign (Result, X);
   end Asinh;

   -----------
   -- Atanh --
   -----------

   function Atanh (X : Float) return Float is
      Y : constant Float := abs X;
   begin
      return Float'Copy_Sign (Log_1 (2.0 * Y / (1.0 - Y)) / 2.0, X);
   end Atanh;

end System.Libm_Single;
