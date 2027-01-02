--  SPDX-License-Identifier: Apache-2.0
--
with SAMD_PAC;

package body SAMD_HAL.SERCOM_Data
  with SPARK_Mode
is
   use type SAMD_PAC.Bits_32;

   --  With CTRLC.DATA32B = 0 only the low bits count: 8 of them, as
   --  CTRLB.CHSIZE says

   function Low (Value : SAMD_PAC.Bits_32) return HAL.Storage_Element
   is (HAL.Storage_Element (Value and 16#FF#));

   procedure Put_USART (Item : HAL.Storage_Element) is
   begin
      U.USART_INT_DATA := SAMD_PAC.Bits_32 (Item);
   end Put_USART;

   procedure Get_USART (Item : out HAL.Storage_Element) is
      Value : constant SAMD_PAC.Bits_32 := U.USART_INT_DATA;
   begin
      Item := Low (Value);
   end Get_USART;

   procedure Put_SPI (Item : HAL.Storage_Element) is
   begin
      U.SPIM_DATA := SAMD_PAC.Bits_32 (Item);
   end Put_SPI;

   procedure Get_SPI (Item : out HAL.Storage_Element) is
      Value : constant SAMD_PAC.Bits_32 := U.SPIM_DATA;
   begin
      Item := Low (Value);
   end Get_SPI;

   procedure Put_I2C (Item : HAL.Storage_Element) is
   begin
      U.I2CM_DATA := SAMD_PAC.Bits_32 (Item);
   end Put_I2C;

   procedure Get_I2C (Item : out HAL.Storage_Element) is
      Value : constant SAMD_PAC.Bits_32 := U.I2CM_DATA;
   begin
      Item := Low (Value);
   end Get_I2C;

end SAMD_HAL.SERCOM_Data;
