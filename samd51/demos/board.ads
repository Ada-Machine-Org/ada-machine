--  SPDX-License-Identifier: Apache-2.0
--
--  What the demos share: SERCOM3 as UART at PA22 and PA23, and its clocks and
--  pins

with HAL;
with HAL.Text;
with SAMD_HAL.Clocks;
with SAMD_HAL.Serial;
with SAMD_PAC.SERCOM;

package Board
  with SPARK_Mode
is
   Clock : HAL.Positive_Hertz renames SAMD_HAL.Clocks.SERCOM_Clock;

   package Console is new SAMD_HAL.Serial (SAMD_PAC.SERCOM.SERCOM3);

   package Output is new HAL.Text (Console.Write);

   procedure Start_Console;

   function Image (Status : HAL.Bus_Status) return String
   is (case Status is
         when HAL.Ok               => "Ok",
         when HAL.No_Acknowledge   => "No_Acknowledge",
         when HAL.Arbitration_Lost => "Arbitration_Lost",
         when HAL.Bus_Error        => "Bus_Error",
         when HAL.Timeout          => "Timeout");

end Board;
