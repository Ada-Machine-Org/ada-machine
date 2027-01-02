--  SPDX-License-Identifier: Apache-2.0

with RP_PAC.SIO;

package body RP_HAL.Chip
  with SPARK_Mode
is
   use RP_PAC;

   function Bit (Pin : Pins.Pin_Number) return Bits_30
   is (2 ** Natural (Pin));

   procedure Set_Output (Pin : Pins.Pin_Number; High : Boolean) is
   begin
      if High then
         SIO.GPIO_OUT_SET := (GPIO_OUT_SET => Bit (Pin), others => <>);
      else
         SIO.GPIO_OUT_CLR := (GPIO_OUT_CLR => Bit (Pin), others => <>);
      end if;
   end Set_Output;

   procedure Enable_Output (Pin : Pins.Pin_Number) is
   begin
      SIO.GPIO_OE_SET := (GPIO_OE_SET => Bit (Pin), others => <>);
   end Enable_Output;

end RP_HAL.Chip;
