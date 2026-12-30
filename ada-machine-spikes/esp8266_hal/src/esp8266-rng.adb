--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
package body ESP8266.RNG
  with SPARK_Mode
is

   procedure Get_Word (Value  : out Interfaces.Unsigned_32;
                       Status : in out Machine.RNG.Rng_Status)
   is
      Raw : Interfaces.Unsigned_32;
   begin
      Value := 0;
      if Status /= Machine.RNG.Ok then
         return;                              --  chained: skip if pending
      end if;
      Raw   := ESP8266_PAC.WDEV.WDEV_RAND;
      Value := Raw;
   end Get_Word;

end ESP8266.RNG;
