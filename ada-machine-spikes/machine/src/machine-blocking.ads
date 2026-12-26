--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Root of the blocking execution model. Owned by the spec crate (it
--  hosts contracts); the implementation children (Machine.Blocking.I2C,
--  .Delays, ...) come from crate machine_blocking.
package Machine.Blocking
  with Pure, SPARK_Mode
is
   subtype Milliseconds is Natural;

   --  Default for "is the shifter idle?" formals (Machine.Blocking.
   --  Bus_Claim): a peripheral with one interface never needs to wait
   --  before it is reconfigured.
   function Always_Idle return Boolean is (True);
end Machine.Blocking;
