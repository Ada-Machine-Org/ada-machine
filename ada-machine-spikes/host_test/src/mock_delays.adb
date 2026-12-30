--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
package body Mock_Delays
  with SPARK_Mode
is
   procedure Delay_Us (Us : Machine.Microseconds) is null;
   procedure Delay_Ms (Ms : Machine.Milliseconds) is null;
end Mock_Delays;
