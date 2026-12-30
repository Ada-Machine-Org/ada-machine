--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with Machine.GPIO; use Machine.GPIO;

package body Conformance
  with SPARK_Mode
is

   procedure GPIO16_Set (To : Machine.GPIO.Level) is
   begin
      if To = High then
         ESP8266.GPIO16.Set_High;
      else
         ESP8266.GPIO16.Set_Low;
      end if;
   end GPIO16_Set;

   function GPIO16_Get return Machine.GPIO.Level is
      High_Now : constant Boolean := ESP8266.GPIO16.Is_High;
   begin                       --  volatile call alone (SPARK RM 7.1.3(9))
      return (if High_Now then High else Low);
   end GPIO16_Get;

end Conformance;
