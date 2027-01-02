--  SPDX-License-Identifier: Apache-2.0
--
with Ada.Unchecked_Conversion;

package body STM32_HAL.Port_C_To_H
  with SPARK_Mode
is
   package Types renames STM32_PAC.GPIO;
   use all type Ports.Port_Register;

   function To_Word is new
     Ada.Unchecked_Conversion (Types.MODER_Register, STM32_PAC.Bits_32);
   function To_Word is new
     Ada.Unchecked_Conversion (Types.OTYPER_Register, STM32_PAC.Bits_32);
   function To_Word is new
     Ada.Unchecked_Conversion (Types.OSPEEDR_Register, STM32_PAC.Bits_32);
   function To_Word is new
     Ada.Unchecked_Conversion (Types.PUPDR_Register, STM32_PAC.Bits_32);
   function To_Word is new
     Ada.Unchecked_Conversion (Types.IDR_Register, STM32_PAC.Bits_32);
   function To_Word is new
     Ada.Unchecked_Conversion (Types.AFRL_Register, STM32_PAC.Bits_32);
   function To_Word is new
     Ada.Unchecked_Conversion (Types.AFRH_Register, STM32_PAC.Bits_32);
   function To_MODER is new
     Ada.Unchecked_Conversion (STM32_PAC.Bits_32, Types.MODER_Register);
   function To_OTYPER is new
     Ada.Unchecked_Conversion (STM32_PAC.Bits_32, Types.OTYPER_Register);
   function To_OSPEEDR is new
     Ada.Unchecked_Conversion (STM32_PAC.Bits_32, Types.OSPEEDR_Register);
   function To_PUPDR is new
     Ada.Unchecked_Conversion (STM32_PAC.Bits_32, Types.PUPDR_Register);
   function To_BSRR is new
     Ada.Unchecked_Conversion (STM32_PAC.Bits_32, Types.BSRR_Register);
   function To_AFRL is new
     Ada.Unchecked_Conversion (STM32_PAC.Bits_32, Types.AFRL_Register);
   function To_AFRH is new
     Ada.Unchecked_Conversion (STM32_PAC.Bits_32, Types.AFRH_Register);

   ------------------
   -- Enable_Clock --
   ------------------

   procedure Enable_Clock is
   begin
      Clocks.Enable_GPIO (Letter);
   end Enable_Clock;

   ----------
   -- Read --
   ----------

   procedure Read
     (Register : Ports.Port_Register; Value : out STM32_PAC.Bits_32) is
   begin
      case Register is
         when Mode =>
            declare
               Now : constant Types.MODER_Register := P.MODER;
            begin
               Value := To_Word (Now);
            end;
         when Output_Type =>
            declare
               Now : constant Types.OTYPER_Register := P.OTYPER;
            begin
               Value := To_Word (Now);
            end;
         when Speed =>
            declare
               Now : constant Types.OSPEEDR_Register := P.OSPEEDR;
            begin
               Value := To_Word (Now);
            end;
         when Pull =>
            declare
               Now : constant Types.PUPDR_Register := P.PUPDR;
            begin
               Value := To_Word (Now);
            end;
         when Input =>
            declare
               Now : constant Types.IDR_Register := P.IDR;
            begin
               Value := To_Word (Now);
            end;
         when Set_Reset =>
            --  Write only
            Value := 0;
         when Function_Low =>
            declare
               Now : constant Types.AFRL_Register := P.AFRL;
            begin
               Value := To_Word (Now);
            end;
         when Function_High =>
            declare
               Now : constant Types.AFRH_Register := P.AFRH;
            begin
               Value := To_Word (Now);
            end;
      end case;
   end Read;

   -----------
   -- Write --
   -----------

   procedure Write (Register : Ports.Port_Register; Value : STM32_PAC.Bits_32)
   is
   begin
      case Register is
         when Mode =>
            P.MODER := To_MODER (Value);
         when Output_Type =>
            P.OTYPER := To_OTYPER (Value);
         when Speed =>
            P.OSPEEDR := To_OSPEEDR (Value);
         when Pull =>
            P.PUPDR := To_PUPDR (Value);
         when Input =>
            null;
         when Set_Reset =>
            P.BSRR := To_BSRR (Value);
         when Function_Low =>
            P.AFRL := To_AFRL (Value);
         when Function_High =>
            P.AFRH := To_AFRH (Value);
      end case;
   end Write;

end STM32_HAL.Port_C_To_H;
