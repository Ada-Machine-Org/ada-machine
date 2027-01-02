--  SPDX-License-Identifier: Apache-2.0
--
--  On the STM32F407 the package for SPI1, SPI2 and SPI3 has the name I2S2ext

with STM32_PAC.I2S2ext;

package STM32_HAL.SPI_Registers renames STM32_PAC.I2S2ext;
