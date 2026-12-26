--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Mock_Critical -- Machine.Generic_Critical_Section formals for the host,
--  where nothing preempts the test. Counts Enter/Leave so a check can
--  confirm they stay balanced.
package Mock_Critical
  with SPARK_Mode,
       Abstract_State => (State with External => (Async_Readers, Async_Writers)),
       Initializes    => null
is
   type Mask_State is new Boolean;

   function Enter return Mask_State
     with Volatile_Function, Global => (Input => State);
   procedure Leave (Prev : Mask_State)
     with Global => (In_Out => State);

   function Depth return Integer
     with Volatile_Function, Global => (Input => State);
end Mock_Critical;
