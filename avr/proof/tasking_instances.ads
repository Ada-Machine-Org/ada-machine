--  SPDX-License-Identifier: Apache-2.0
--
--  Only for GNATprove: the driver with interrupts, for two USARTs of the
--  ATmega2560

pragma SPARK_Mode;
pragma Profile (Jorvik);
pragma Partition_Elaboration_Policy (Sequential);
with AVR_HAL.Buffered_Serial;
with AVR_PAC.USART;

package Tasking_Instances is

   package Serial_0 is new AVR_HAL.Buffered_Serial (AVR_PAC.USART.USART0);
   package Serial_3 is new
     AVR_HAL.Buffered_Serial
       (AVR_PAC.USART.USART3,
        Transmit_Capacity => 1,
        Receive_Capacity  => 100);

end Tasking_Instances;
