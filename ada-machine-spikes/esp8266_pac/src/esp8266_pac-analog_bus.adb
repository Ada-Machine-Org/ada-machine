--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
package body ESP8266_PAC.Analog_Bus
  with SPARK_Mode
is
   --  The address is given here and not to the linker, so that the crate also
   --  links where there is no such ROM.
   --
   --  Not in the specification: when another unit calls a subprogram that has
   --  an address clause, GNAT-LLVM 16.1 jumps to the variable in which it
   --  keeps the address. From this body it calls the right one.
   procedure ROM_Write (Block, Host, Register : Unsigned_32;
                        Msb, Lsb              : Bit;
                        Value                 : Unsigned_32)
     with Import, Convention => C,
          Address => System'To_Address (16#4000_730C#),
          Global  => (In_Out => Host_2),
          Always_Terminates;

   procedure Write (F : Field) is
   begin
      ROM_Write (F.Block, F.Host, F.Register, F.Msb, F.Lsb, F.Value);
   end Write;

end ESP8266_PAC.Analog_Bus;
