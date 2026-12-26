--  System.GCC_Builtins (body) -- added for Ada Machine (fork of avrada_rts
--  2.0.1, see README.md), 2026-12-26: the single-instruction builtins as
--  inline assembler instead of __builtin_avr_* intrinsics, so they also
--  link with GNAT-LLVM, which has none of those builtins (issue #7). The
--  generated code with GCC is the same instruction.

with System.Machine_Code; use System.Machine_Code;

package body System.GCC_Builtins is

   procedure nop is
   begin
      Asm ("nop", Volatile => True);
   end nop;

   procedure sei is
   begin
      Asm ("sei", Volatile => True);
   end sei;

   procedure cli is
   begin
      Asm ("cli", Volatile => True);
   end cli;

   procedure sleep is
   begin
      Asm ("sleep", Volatile => True);
   end sleep;

   procedure wdr is
   begin
      Asm ("wdr", Volatile => True);
   end wdr;

   function swap (B : U8) return U8 is
      R : U8;
   begin
      Asm ("swap %0",
           Outputs => U8'Asm_Output ("=r", R),
           Inputs  => U8'Asm_Input ("0", B));
      return R;
   end swap;

end System.GCC_Builtins;
