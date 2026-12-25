--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
generic
   with procedure Set (To : Level);     --  drive the pin level; never blocks
package Machine.GPIO.Generic_Digital_Out
  with Pure, SPARK_Mode
is end Machine.GPIO.Generic_Digital_Out;
