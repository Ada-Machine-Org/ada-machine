--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with RP2040.GPIO;
with Machine.GPIO.Generic_Digital_Out, Machine.GPIO.Generic_Digital_In;
use Machine.GPIO;

package body Conformance
  with SPARK_Mode
is

   procedure GPIO5_Set (To : Machine.GPIO.Level) is
   begin
      if To = High then
         RP2040.GPIO.Set_High (5);
      else
         RP2040.GPIO.Set_Low (5);
      end if;
   end GPIO5_Set;

   package GPIO5_Check is new Machine.GPIO.Generic_Digital_Out
     (Set => GPIO5_Set);

   function GPIO6_Get return Machine.GPIO.Level is
      High_Now : constant Boolean := RP2040.GPIO.Is_High (6);
   begin                       --  volatile call alone (SPARK RM 7.1.3(9))
      return (if High_Now then High else Low);
   end GPIO6_Get;

   package GPIO6_Check is new Machine.GPIO.Generic_Digital_In
     (Get => GPIO6_Get);

end Conformance;
