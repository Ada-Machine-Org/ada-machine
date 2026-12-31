--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with System.Machine_Code; use System.Machine_Code;

package body ATmega328P.Flash
  with SPARK_Mode, Refined_State => (Contents => null)     --  not a variable
is
   use ATmega328P_PAC.Self_Programming;

   procedure Load (From : Unsigned_16; Value : out Unsigned_8)
     with Inline_Always;

   procedure Load (From : Unsigned_16; Value : out Unsigned_8)
     with SPARK_Mode => Off    --  inline assembler
   is
   begin
      Asm ("lpm %0, Z",
           Outputs  => Unsigned_8'Asm_Output ("=r", Value),
           Inputs   => Unsigned_16'Asm_Input ("z", From),
           Volatile => True);
   end Load;

   procedure Read (From : Address; Data : out Machine.Byte) is
      Value : Unsigned_8;
   begin
      Load (Unsigned_16 (From), Value);
      Data := Machine.Byte (Value);
   end Read;

   --  Word goes to R1:R0, and R1 has to be 0 again afterwards. SPM counts
   --  only within four cycles after the write to SPMCSR (I/O register
   --  16#37#), so nothing may come between the two.
   procedure Store (Cmd : Unsigned_8; At_Address, Word : Unsigned_16)
     with Inline_Always, Global => (Output => SPMCSR);

   procedure Store (Cmd : Unsigned_8; At_Address, Word : Unsigned_16)
     with SPARK_Mode => Off    --  inline assembler
   is
   begin
      Asm ("movw r0, %2" & ASCII.LF & ASCII.HT
           & "out 0x37, %0" & ASCII.LF & ASCII.HT
           & "spm" & ASCII.LF & ASCII.HT
           & "clr r1",
           Inputs   => (Unsigned_8'Asm_Input ("r", Cmd),
                        Unsigned_16'Asm_Input ("z", At_Address),
                        Unsigned_16'Asm_Input ("r", Word)),
           Clobber  => "r0",
           Volatile => True);
   end Store;

   procedure Perform (What       : Action;
                      At_Address : Address;
                      Word       : Unsigned_16)
   is
      Status : Unsigned_8;
   begin
      Store (Action'Enum_Rep (What), Unsigned_16 (At_Address), Word);
      loop
         Status := SPMCSR;
         exit when (Status and SPMCSR_SPMEN) = 0;
      end loop;
   end Perform;

end ATmega328P.Flash;
