--  SPDX-License-Identifier: GPL-3.0-or-later WITH GCC-exception-3.1
--
--  System.SAMD51_Clocks: brings the processor to SYSCLK_MHz. Afterwards
--
--    generator 0    processor, from PLL 0
--    generator 11   1 MHz for PLL 0, if there is no crystal
--    DFLL           48 MHz, on, for the application: USB needs a generator
--
--  and everything else of the clock controller is as after a reset, also if a
--  boot loader has used it.

pragma Restrictions (No_Elaboration_Code);

with System.Clock_Status;

package System.SAMD51_Clocks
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

end System.SAMD51_Clocks;
