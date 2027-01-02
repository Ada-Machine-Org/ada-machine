--  SPDX-License-Identifier: Apache-2.0
--
--  Pins: connect them to a peripheral, or use them as an output. For the chips
--  with two ports, A and B.
--
--  Registers: chapter 32 of the data sheet. Which function of a pin is what:
--  table 6-1.

with SAMD_PAC.PORT;

package SAMD_HAL.Pins
  with SPARK_Mode
is
   type Port_Name is (A, B);
   type Pin_Number is range 0 .. 31;

   procedure Connect
     (Port       : Port_Name;
      Pin        : Pin_Number;
      Peripheral : SAMD_PAC.PORT.PMUXE_Field);
   --  Peripheral: PMUXE_C and so on. The peripheral then controls direction
   --  and level.

   procedure Make_Output (Port : Port_Name; Pin : Pin_Number; High : Boolean);
   --  The pin has the level High from the beginning

   procedure Set (Port : Port_Name; Pin : Pin_Number; High : Boolean);

end SAMD_HAL.Pins;
