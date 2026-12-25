--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
generic
   with function Get return Level;      --  read the pin level; never blocks
package Machine.GPIO.Generic_Digital_In
  with Pure, SPARK_Mode
is end Machine.GPIO.Generic_Digital_In;
