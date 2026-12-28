--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Root of the asynchronous execution model (contract host; the adapter
--  children come from crate machine_async).
package Machine.Async
  with Pure, SPARK_Mode
is
   --  Default for "is the shifter idle?" formals (Machine.Async.
   --  Bus_Claim): a peripheral with one interface never needs to wait
   --  before it is reconfigured.
   function Always_Idle return Boolean is (True);
end Machine.Async;
