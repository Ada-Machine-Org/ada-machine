--  SPDX-License-Identifier: Apache-2.0
--
with SAMD_HAL.Pins;
with SAMD_PAC.PORT;

package body Board
  with SPARK_Mode
is
   procedure Start_Console is
      Status : HAL.Bus_Status;
   begin
      SAMD_HAL.Clocks.Enable_Source;
      SAMD_HAL.Clocks.Enable_SERCOM (3);
      SAMD_HAL.Pins.Connect (SAMD_HAL.Pins.A, 22, SAMD_PAC.PORT.PMUXE_C);
      SAMD_HAL.Pins.Connect (SAMD_HAL.Pins.A, 23, SAMD_PAC.PORT.PMUXE_C);
      Console.Configure (Clock, Baud => 115_200, Status => Status);
      --  If Status is not Ok, there is no way to say it
      pragma Unreferenced (Status);
   end Start_Console;

end Board;
