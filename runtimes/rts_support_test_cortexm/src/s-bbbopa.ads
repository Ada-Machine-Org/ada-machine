--  SPDX-License-Identifier: GPL-3.0-or-later WITH GCC-exception-3.1
--
--  System.BB.Board_Parameters for the MPS2 boards of QEMU

pragma Restrictions (No_Elaboration_Code);

package System.BB.Board_Parameters is
   pragma Pure;

   Main_Clock_Frequency : constant := 25_000_000;
   --  SYSCLK_FRQ in QEMU's hw/arm/mps2.c
end System.BB.Board_Parameters;
