--  SPDX-License-Identifier: Apache-2.0
--
--  As Board, with the interrupt. Only for the profile light_tasking.

pragma Partition_Elaboration_Policy (Sequential);
--  SPARK asks for this if there are protected objects

with RP_HAL.Serial_Interrupt;
with RP_PAC.UART;

package Interrupt_Board
  with SPARK_Mode
is
   package Console is new
     RP_HAL.Serial_Interrupt (RP_PAC.UART.UART0, Capacity => 100);

   procedure Start_Console;

end Interrupt_Board;
