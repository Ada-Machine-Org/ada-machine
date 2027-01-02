--  SPDX-License-Identifier: Apache-2.0
--
--  SERCOM3 with its interrupts. An own package, because a protected object
--  must be at library level.

pragma Partition_Elaboration_Policy (Sequential);
--  SPARK wants it for tasks and protected objects

with HAL.Text;
with SAMD_HAL.Serial_Interrupt;
with SAMD_PAC.SERCOM;

package Serial_Port
  with SPARK_Mode
is
   package Console is new
     SAMD_HAL.Serial_Interrupt
       (SAMD_PAC.SERCOM.SERCOM3,
        Transmit_Capacity => 16,
        Receive_Capacity  => 32);

   package Output is new HAL.Text (Console.Write);

end Serial_Port;
