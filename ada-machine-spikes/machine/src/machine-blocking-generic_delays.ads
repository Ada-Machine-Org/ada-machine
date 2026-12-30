--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Delaying is inherently blocking, so the delays contract lives under
--  the blocking model.
generic
   with procedure Delay_Us (Us : Microseconds);  --  wait at least Us
   with procedure Delay_Ms (Ms : Milliseconds);  --  wait at least Ms
package Machine.Blocking.Generic_Delays
  with Pure, SPARK_Mode
is end Machine.Blocking.Generic_Delays;
