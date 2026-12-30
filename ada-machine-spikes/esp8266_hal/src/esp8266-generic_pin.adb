--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
package body ESP8266.Generic_Pin
  with SPARK_Mode
is
   use Machine.GPIO;

   procedure Set (To : Machine.GPIO.Level) is
   begin
      case To is
         when High => GPIO.Set_High (Pin);
         when Low  => GPIO.Set_Low (Pin);
      end case;
   end Set;

   function Get return Machine.GPIO.Level is
      High_Now : constant Boolean := GPIO.Is_High (Pin);
   begin                       --  volatile call alone (SPARK RM 7.1.3(9))
      return (if High_Now then High else Low);
   end Get;

   procedure Configure_Output (Initial : Machine.GPIO.Level) is
   begin
      Set (Initial);
      GPIO.Configure (Pin, GPIO.Output);
   end Configure_Output;

   procedure Configure_Open_Drain
     (Initial : Machine.GPIO.Level := Machine.GPIO.High;
      P       : GPIO.Pull          := GPIO.Floating) is
   begin
      Set (Initial);
      GPIO.Configure (Pin, GPIO.Open_Drain, P);
   end Configure_Open_Drain;

   procedure Configure_Input (P : GPIO.Pull := GPIO.Floating) is
   begin
      GPIO.Configure (Pin, GPIO.Input, P);
   end Configure_Input;

end ESP8266.Generic_Pin;
