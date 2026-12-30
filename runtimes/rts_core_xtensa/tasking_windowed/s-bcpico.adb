--  SPDX-License-Identifier: GPL-3.0-or-later WITH GCC-exception-3.1
--
--  A new thread with the windowed ABI. Context_Switch ends with "retw", which
--  finds no register window of a caller and takes a0 to a3 from below the
--  stack pointer. So the stack gets what a call4 from __gnat_thread_start
--  would have left there:
--
--    Top                 end of the stack
--    Top - 32 .. - 20    room for a4 to a7 of __gnat_thread_start
--    Top - 32 = A1       its stack pointer
--    A1 - 12             Top, the link to the frame above
--    A1 - 16             stack pointer of the callee (Context_Switch)
--    A1 - 32 .. - 20     a0 = 0, a1 = A1, a2 = Program_Counter, a3 = Argument

separate (System.BB.CPU_Primitives)
procedure Initialize_Context
  (Buffer          : not null access Context_Buffer;
   Program_Counter : System.Address;
   Argument        : System.Address;
   Stack_Pointer   : System.Address)
is
   Thread_Start : constant Word
     with Import, Convention => Asm, External_Name => "__gnat_thread_start";

   Align : constant Address := CPU_Specific.Stack_Alignment;
   Top   : constant Address := Stack_Pointer - Stack_Pointer mod Align;
   A1    : constant Address := Top - 32;

   Link  : Address with Import, Address => A1 - 12;
   Frame : array (0 .. 3) of Address with Import, Address => A1 - 32;

   Call4 : constant := 2 ** 30;
   --  The upper two bits of a return address are the size of the window
begin
   --  The environment task runs already

   if Program_Counter = Null_Address then
      return;
   end if;

   Link  := Top;
   Frame := (Null_Address, A1, Program_Counter, Argument);

   Buffer.all :=
     (0      => (Thread_Start'Address and 2 ** 30 - 1) or Call4,
      1      => A1 - 16,
      others => 0);
end Initialize_Context;
