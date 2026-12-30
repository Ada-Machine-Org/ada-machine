--  SPDX-License-Identifier: GPL-3.0-or-later WITH GCC-exception-3.1
--
--  System.Interrupt_Lock for AVR: the bit I of the status register

with System.Machine_Code; use System.Machine_Code;

package body System.Interrupt_Lock
  with SPARK_Mode => Off
is
   type Byte is mod 2 ** 8 with Size => 8;

   -------------
   -- Acquire --
   -------------

   procedure Acquire (Before : out Previous) is
      Status : Byte;
   begin
      Asm ("in %0, 0x3f" & ASCII.LF & ASCII.HT & "cli",
           Outputs  => Byte'Asm_Output ("=r", Status),
           Clobber  => "memory",
           Volatile => True);
      Before := Previous (Status);
   end Acquire;

   -------------
   -- Release --
   -------------

   procedure Release (Before : Previous) is
   begin
      Asm ("out 0x3f, %0",
           Inputs   => Byte'Asm_Input ("r", Byte (Before)),
           Clobber  => "memory",
           Volatile => True);
   end Release;

end System.Interrupt_Lock;
