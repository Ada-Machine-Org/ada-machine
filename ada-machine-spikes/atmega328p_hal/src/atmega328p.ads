--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  ATmega328P -- L2 root package (§6.1): child packages carry the
--  standardized names/profiles of the portable convention (.SPI,
--  .Delays, .GPIO, ...) plus whatever native surface this spike needs.
--  A type declaration and no "with" clauses here: Pure holds, not just
--  Preelaborate (the child packages that actually touch hardware state
--  stay at Preelaborate, as they must).
package ATmega328P
  with Pure, SPARK_Mode
is
   --  The I/O pins by their datasheet names (§6.1): port and bit are one
   --  value, and a pin the chip does not have cannot be written down. PC6
   --  is missing because it is the reset pin unless a fuse says otherwise.
   type Pin_Id is
     (PB0, PB1, PB2, PB3, PB4, PB5, PB6, PB7,
      PC0, PC1, PC2, PC3, PC4, PC5,
      PD0, PD1, PD2, PD3, PD4, PD5, PD6, PD7)
     with Discard_Names;     --  no table of the names in the program

   --  The same as the registers see it.
   type Port_Id is (Port_B, Port_C, Port_D);
   type Bit_Number is range 0 .. 7;
   function Port_Of (Pin : Pin_Id) return Port_Id is
     (case Pin is
         when PB0 .. PB7 => Port_B,
         when PC0 .. PC5 => Port_C,
         when PD0 .. PD7 => Port_D);
   function Bit_Of (Pin : Pin_Id) return Bit_Number is
     (case Pin is
         when PB0 .. PB7 => Pin_Id'Pos (Pin) - Pin_Id'Pos (PB0),
         when PC0 .. PC5 => Pin_Id'Pos (Pin) - Pin_Id'Pos (PC0),
         when PD0 .. PD7 => Pin_Id'Pos (Pin) - Pin_Id'Pos (PD0));
end ATmega328P;
