--  SPDX-License-Identifier: Apache-2.0
--
--  A byte to and from the register DATA of a SERCOM. This package is only here
--  because the SAMD51 has DATA as a number of 32 bits, and the SAMD21 as a
--  record of 16 or 32 bits or a number of 8 bits.

with HAL;
with SAMD_PAC.SERCOM;

generic
   with package U is new SAMD_PAC.SERCOM.Instance (<>);
package SAMD_HAL.SERCOM_Data
  with SPARK_Mode
is
   procedure Put_USART (Item : HAL.Storage_Element)
   with Inline;
   procedure Get_USART (Item : out HAL.Storage_Element)
   with Inline;
   procedure Put_SPI (Item : HAL.Storage_Element)
   with Inline;
   procedure Get_SPI (Item : out HAL.Storage_Element)
   with Inline;
   procedure Put_I2C (Item : HAL.Storage_Element)
   with Inline;
   procedure Get_I2C (Item : out HAL.Storage_Element)
   with Inline;
end SAMD_HAL.SERCOM_Data;
