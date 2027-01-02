--  SPDX-License-Identifier: Apache-2.0
--
--  The controller of an SPI bus with bytes, highest bit first, without
--  interrupts:
--
--     package Controller is
--       new STM32_HAL.SPI_Controller (STM32_HAL.SPI_Registers.SPI1);
--
--  Transfer has the profile that HAL.SPI_Bus needs. The pin that selects a
--  device is not part of it: NSS of the peripheral is not used.
--
--  Registers: RM0090, chapter 28.5; RM0390, chapter 26.7. The instances
--  I2S2ext and I2S3ext, which are in the same package on the STM32F407, can
--  only receive or send for an I2S: do not use them here.

with HAL;
with STM32_HAL.SPI_Registers;

generic
   with package S is new STM32_HAL.SPI_Registers.Instance (<>);
   Polls : Positive := Default_Polls;
package STM32_HAL.SPI_Controller
  with SPARK_Mode
is
   use type HAL.Hertz;
   use type HAL.Storage_Offset;

   procedure Configure
     (Clock : HAL.Positive_Hertz;
      Speed : HAL.Positive_Hertz;
      Mode  : HAL.SPI_Mode)
   with Pre => Clock / 256 < Speed;
   --  Also switches on the clock of the peripheral. Clock is that of its bus:
   --  APB2 for SPI1, APB1 for SPI2 and SPI3. The speed is Clock divided by a
   --  power of 2 from 2 to 256, and never more than Speed

   procedure Transfer
     (Data_Out : HAL.Storage_Array;
      Data_In  : out HAL.Storage_Array;
      Status   : out HAL.Bus_Status)
   with
     Pre =>
       Data_Out'Length in HAL.Transfer_Length
       and then Data_In'Length = Data_Out'Length,
     Always_Terminates;
   --  Status is Ok or Timeout

end STM32_HAL.SPI_Controller;
