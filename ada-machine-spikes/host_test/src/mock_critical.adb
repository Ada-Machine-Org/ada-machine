--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
package body Mock_Critical
  with SPARK_Mode => Off,    --  Enter counts on purpose (a side effect)
       Refined_State => (State => Level)
is
   Level : Integer := 0;

   function Enter return Mask_State is
   begin
      Level := Level + 1;
      return False;
   end Enter;

   procedure Leave (Prev : Mask_State) is
      pragma Unreferenced (Prev);
   begin
      Level := Level - 1;
   end Leave;

   function Depth return Integer is (Level);
end Mock_Critical;
