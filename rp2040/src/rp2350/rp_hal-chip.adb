--  SPDX-License-Identifier: Apache-2.0

with RP_PAC.SIO;

package body RP_HAL.Chip
  with SPARK_Mode
is
   use RP_PAC;
   use type Bits_32;

   function Bit (Pin : Pins.Pin_Number) return Bits_32
   is (2 ** Natural (Pin));

   procedure Set_Output (Pin : Pins.Pin_Number; High : Boolean) is
   begin
      if High then
         SIO.SIO.GPIO_OUT_SET := Bit (Pin);
      else
         SIO.SIO.GPIO_OUT_CLR := Bit (Pin);
      end if;
   end Set_Output;

   procedure Enable_Output (Pin : Pins.Pin_Number) is
   begin
      SIO.SIO.GPIO_OE_SET := Bit (Pin);
   end Enable_Output;

end RP_HAL.Chip;
