--  SPDX-License-Identifier: Apache-2.0
--
--  A protected object with an interrupt must be at library level

--  SPARK wants these for protected objects
pragma Profile (Jorvik);
pragma Partition_Elaboration_Policy (Sequential);

with STM32_HAL.Interrupt_Serial;
with STM32_PAC.USART;

package Serial_Events_Port
  with SPARK_Mode
is
   package Port is new
     STM32_HAL.Interrupt_Serial
       (STM32_PAC.USART.USART2,
        Send_Capacity    => 8,
        Receive_Capacity => 16);
end Serial_Events_Port;
