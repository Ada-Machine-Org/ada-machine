--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
package body Boot
  with SPARK_Mode
is
   type Bit_Number is mod 2 ** 3;

   procedure Add (Value : Byte; To : in out Checksum) is
   begin
      To := To xor Checksum (Value) * 256;
      for Bit in Bit_Number loop
         To := (if To >= 16#8000# then (To * 2) xor 16#1021# else To * 2);
      end loop;
   end Add;
end Boot;
