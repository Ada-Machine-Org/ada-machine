--  SPDX-License-Identifier: Apache-2.0
--
package body AVR_HAL.Pin
  with SPARK_Mode
is
   use type AVR_PAC.Bits_8;

   Mask : constant AVR_PAC.Bits_8 := 2 ** Number;

   --  In SPARK a register must be copied before it is used in an expression

   procedure Make_Output is
      Old : constant AVR_PAC.Bits_8 := P.DDR;
   begin
      P.DDR := Old or Mask;
   end Make_Output;

   procedure Make_Input is
      Old : constant AVR_PAC.Bits_8 := P.DDR;
   begin
      P.DDR := Old and not Mask;
   end Make_Input;

   procedure Set_High is
      Old : constant AVR_PAC.Bits_8 := P.PORT;
   begin
      P.PORT := Old or Mask;
   end Set_High;

   procedure Set_Low is
      Old : constant AVR_PAC.Bits_8 := P.PORT;
   begin
      P.PORT := Old and not Mask;
   end Set_Low;

   procedure Toggle is
   begin
      --  Writing 1 to the register for reading changes the pin
      P.PIN := Mask;
   end Toggle;

   procedure Read (High : out Boolean) is
      Value : constant AVR_PAC.Bits_8 := P.PIN;
   begin
      High := (Value and Mask) /= 0;
   end Read;

end AVR_HAL.Pin;
