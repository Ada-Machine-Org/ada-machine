--  SPDX-License-Identifier: Apache-2.0
--
--  Only for GNATprove, which analyzes the instances of a generic package, not
--  the package itself. These are for every AVR with a TWI, an SPI and a 16-bit
--  timer 1.

pragma SPARK_Mode;
with AVR_HAL.I2C;
with AVR_HAL.Pin;
with AVR_HAL.Serial;
with AVR_HAL.SPI;
with AVR_HAL.Stopwatch;
with AVR_PAC.PORT;
with AVR_PAC.TC16;
with AVR_PAC.USART;

package Classic_Instances is

   package Serial is new AVR_HAL.Serial (AVR_PAC.USART.USART0);
   package I2C is new AVR_HAL.I2C;
   package SPI is new AVR_HAL.SPI;
   package Pin_0 is new AVR_HAL.Pin (AVR_PAC.PORT.PORTB, Number => 0);
   package Pin_7 is new AVR_HAL.Pin (AVR_PAC.PORT.PORTD, Number => 7);
   package Stopwatch is new AVR_HAL.Stopwatch (AVR_PAC.TC16.TC1);

end Classic_Instances;
