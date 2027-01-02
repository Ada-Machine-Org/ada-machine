--  SPDX-License-Identifier: Apache-2.0
--
--  The driver with interrupts, which needs the profile light_tasking

pragma Partition_Elaboration_Policy (Sequential);
--  SPARK wants it for tasks and protected objects

with SAMD_HAL.Serial_Interrupt;
with SAMD_PAC.SERCOM;

package SAMD_Interrupt_Instances
  with SPARK_Mode
is
   package Console is new
     SAMD_HAL.Serial_Interrupt (SAMD_PAC.SERCOM.SERCOM3);

end SAMD_Interrupt_Instances;
