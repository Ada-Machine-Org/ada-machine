--  SPDX-License-Identifier: Apache-2.0
--
with Interfaces;
with SAMD_HAL.Port_Registers;
with SAMD_PAC;

package body SAMD_HAL.Pins
  with SPARK_Mode
is
   use SAMD_HAL.Port_Registers;

   subtype Pair_Of_Pins is SAMD_PAC.PORT.GROUP0_PMUX_Element;
   subtype PMUXE_Field is SAMD_PAC.PORT.PMUXE_Field;

   function Mask (Pin : Pin_Number) return SAMD_PAC.Bits_32
   is (Interfaces.Shift_Left (1, Natural (Pin)));

   procedure Select_Function
     (Pair       : in out Pair_Of_Pins;
      Odd        : Boolean;
      Peripheral : PMUXE_Field);
   --  One register PMUX is for two pins

   procedure Select_Function
     (Pair       : in out Pair_Of_Pins;
      Odd        : Boolean;
      Peripheral : PMUXE_Field) is
   begin
      if Odd then
         Pair.PMUXO := SAMD_PAC.PORT.PMUXO_Field (Peripheral);
      else
         Pair.PMUXE := Peripheral;
      end if;
   end Select_Function;

   procedure Connect
     (Port : Port_Name; Pin : Pin_Number; Peripheral : PMUXE_Field)
   is
      Number : constant Natural := Natural (Pin);
      Odd    : constant Boolean := Number mod 2 = 1;
   begin
      case Port is
         when A =>
            Select_Function (GROUP0_PMUX (Number / 2), Odd, Peripheral);
            GROUP0_PINCFG (Number) := (PMUXEN => True, others => <>);

         when B =>
            Select_Function (GROUP1_PMUX (Number / 2), Odd, Peripheral);
            GROUP1_PINCFG (Number) := (PMUXEN => True, others => <>);
      end case;
   end Connect;

   procedure Make_Output (Port : Port_Name; Pin : Pin_Number; High : Boolean)
   is
      Number : constant Natural := Natural (Pin);
   begin
      Set (Port, Pin, High);
      case Port is
         when A =>
            GROUP0_PINCFG (Number) := (others => <>);
            GROUP0_DIRSET := Mask (Pin);

         when B =>
            GROUP1_PINCFG (Number) := (others => <>);
            GROUP1_DIRSET := Mask (Pin);
      end case;
   end Make_Output;

   procedure Set (Port : Port_Name; Pin : Pin_Number; High : Boolean) is
   begin
      case Port is
         when A =>
            if High then
               GROUP0_OUTSET := Mask (Pin);
            else
               GROUP0_OUTCLR := Mask (Pin);
            end if;

         when B =>
            if High then
               GROUP1_OUTSET := Mask (Pin);
            else
               GROUP1_OUTCLR := Mask (Pin);
            end if;
      end case;
   end Set;

end SAMD_HAL.Pins;
