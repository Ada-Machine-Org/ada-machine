--  SPDX-License-Identifier: Apache-2.0
--
--  The registers of the ports A and B. They are in the package itself here,
--  and in an instance of a generic package for the SAMD21, which has them at
--  two addresses.

with SAMD_PAC.PORT;

package SAMD_HAL.Port_Registers
  with SPARK_Mode
is
   use SAMD_PAC;

   GROUP0_DIRSET : Bits_32 renames
     SAMD_PAC.PORT.GROUP0_DIRSET;
   GROUP0_OUTSET : Bits_32 renames
     SAMD_PAC.PORT.GROUP0_OUTSET;
   GROUP0_OUTCLR : Bits_32 renames
     SAMD_PAC.PORT.GROUP0_OUTCLR;
   GROUP0_PMUX : PORT.GROUP0_PMUX_Array renames
     SAMD_PAC.PORT.GROUP0_PMUX;
   GROUP0_PINCFG : PORT.GROUP0_PINCFG_Array renames
     SAMD_PAC.PORT.GROUP0_PINCFG;

   GROUP1_DIRSET : Bits_32 renames
     SAMD_PAC.PORT.GROUP1_DIRSET;
   GROUP1_OUTSET : Bits_32 renames
     SAMD_PAC.PORT.GROUP1_OUTSET;
   GROUP1_OUTCLR : Bits_32 renames
     SAMD_PAC.PORT.GROUP1_OUTCLR;
   GROUP1_PMUX : PORT.GROUP0_PMUX_Array renames
     SAMD_PAC.PORT.GROUP1_PMUX;
   GROUP1_PINCFG : PORT.GROUP0_PINCFG_Array renames
     SAMD_PAC.PORT.GROUP1_PINCFG;

end SAMD_HAL.Port_Registers;
