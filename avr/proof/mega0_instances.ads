--  SPDX-License-Identifier: Apache-2.0
--
--  Only for GNATprove: the UART of the ATmega4809

pragma SPARK_Mode;
with AVR_HAL.Mega0_Serial;
with AVR_PAC.USART;

package Mega0_Instances is

   package Serial_0 is new AVR_HAL.Mega0_Serial (AVR_PAC.USART.USART0);
   package Serial_3 is new AVR_HAL.Mega0_Serial (AVR_PAC.USART.USART3);

end Mega0_Instances;
