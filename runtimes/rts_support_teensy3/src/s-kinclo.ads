--  SPDX-License-Identifier: GPL-3.0-or-later WITH GCC-exception-3.1
--
--  System.Kinetis_Clocks: brings the clocks up as System.BB.Board_Parameters
--  says. The start-up code calls Initialize before the main program.

pragma Restrictions (No_Elaboration_Code);

with System.Clock_Status;

package System.Kinetis_Clocks
  with SPARK_Mode,
       Abstract_State => (Hardware with External),
       Initializes    => Hardware
is
   pragma Preelaborate;

   procedure Setup (Result : out System.Clock_Status.Status)
     with Global => (In_Out => Hardware), Always_Terminates;

   procedure Initialize
     with Export, Convention => C, External_Name => "__gnat_clock_init",
          Global => (In_Out => Hardware,
                     Output => System.Clock_Status.Current),
          Always_Terminates;
end System.Kinetis_Clocks;
