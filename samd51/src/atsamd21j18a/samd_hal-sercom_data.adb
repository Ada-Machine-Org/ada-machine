--  SPDX-License-Identifier: Apache-2.0
--
with SAMD_PAC;

package body SAMD_HAL.SERCOM_Data
  with SPARK_Mode
is
   use type SAMD_PAC.Bits_9;

   function Low (Value : SAMD_PAC.Bits_9) return HAL.Storage_Element
   is (HAL.Storage_Element (Value and 16#FF#));

   procedure Put_USART (Item : HAL.Storage_Element) is
   begin
      U.USART_INT_DATA := (DATA => SAMD_PAC.Bits_9 (Item), others => <>);
   end Put_USART;

   procedure Get_USART (Item : out HAL.Storage_Element) is
      Value : constant SAMD_PAC.SERCOM.USART_INT_DATA_Register :=
        U.USART_INT_DATA;
   begin
      Item := Low (Value.DATA);
   end Get_USART;

   procedure Put_SPI (Item : HAL.Storage_Element) is
   begin
      U.SPIM_DATA := (DATA => SAMD_PAC.Bits_9 (Item), others => <>);
   end Put_SPI;

   procedure Get_SPI (Item : out HAL.Storage_Element) is
      Value : constant SAMD_PAC.SERCOM.SPIM_DATA_Register := U.SPIM_DATA;
   begin
      Item := Low (Value.DATA);
   end Get_SPI;

   procedure Put_I2C (Item : HAL.Storage_Element) is
   begin
      U.I2CM_DATA := SAMD_PAC.Bits_8 (Item);
   end Put_I2C;

   procedure Get_I2C (Item : out HAL.Storage_Element) is
      Value : constant SAMD_PAC.Bits_8 := U.I2CM_DATA;
   begin
      Item := HAL.Storage_Element (Value);
   end Get_I2C;

end SAMD_HAL.SERCOM_Data;
