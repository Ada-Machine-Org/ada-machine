--  SPDX-License-Identifier: Apache-2.0
--
--  On the STM32F446 the package for SPI1 to SPI4 has the name SPI

with STM32_PAC.SPI;

package STM32_HAL.SPI_Registers renames STM32_PAC.SPI;
