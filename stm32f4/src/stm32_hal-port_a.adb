--  SPDX-License-Identifier: Apache-2.0
--
with Ada.Unchecked_Conversion;
with STM32_HAL.Clocks;
with STM32_PAC.GPIOA;

package body STM32_HAL.Port_A
  with SPARK_Mode
is
   package P renames STM32_PAC.GPIOA;
   use all type Ports.Port_Register;

   function To_Word is new
     Ada.Unchecked_Conversion (P.MODER_Register, STM32_PAC.Bits_32);
   function To_Word is new
     Ada.Unchecked_Conversion (P.OTYPER_Register, STM32_PAC.Bits_32);
   function To_Word is new
     Ada.Unchecked_Conversion (P.OSPEEDR_Register, STM32_PAC.Bits_32);
   function To_Word is new
     Ada.Unchecked_Conversion (P.PUPDR_Register, STM32_PAC.Bits_32);
   function To_Word is new
     Ada.Unchecked_Conversion (P.IDR_Register, STM32_PAC.Bits_32);
   function To_Word is new
     Ada.Unchecked_Conversion (P.AFRL_Register, STM32_PAC.Bits_32);
   function To_Word is new
     Ada.Unchecked_Conversion (P.AFRH_Register, STM32_PAC.Bits_32);
   function To_MODER is new
     Ada.Unchecked_Conversion (STM32_PAC.Bits_32, P.MODER_Register);
   function To_OTYPER is new
     Ada.Unchecked_Conversion (STM32_PAC.Bits_32, P.OTYPER_Register);
   function To_OSPEEDR is new
     Ada.Unchecked_Conversion (STM32_PAC.Bits_32, P.OSPEEDR_Register);
   function To_PUPDR is new
     Ada.Unchecked_Conversion (STM32_PAC.Bits_32, P.PUPDR_Register);
   function To_BSRR is new
     Ada.Unchecked_Conversion (STM32_PAC.Bits_32, P.BSRR_Register);
   function To_AFRL is new
     Ada.Unchecked_Conversion (STM32_PAC.Bits_32, P.AFRL_Register);
   function To_AFRH is new
     Ada.Unchecked_Conversion (STM32_PAC.Bits_32, P.AFRH_Register);

   ------------------
   -- Enable_Clock --
   ------------------

   procedure Enable_Clock is
   begin
      Clocks.Enable_GPIO (Clocks.A);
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
               Now : constant P.MODER_Register := P.MODER;
            begin
               Value := To_Word (Now);
            end;
         when Output_Type =>
            declare
               Now : constant P.OTYPER_Register := P.OTYPER;
            begin
               Value := To_Word (Now);
            end;
         when Speed =>
            declare
               Now : constant P.OSPEEDR_Register := P.OSPEEDR;
            begin
               Value := To_Word (Now);
            end;
         when Pull =>
            declare
               Now : constant P.PUPDR_Register := P.PUPDR;
            begin
               Value := To_Word (Now);
            end;
         when Input =>
            declare
               Now : constant P.IDR_Register := P.IDR;
            begin
               Value := To_Word (Now);
            end;
         when Set_Reset =>
            --  Write only
            Value := 0;
         when Function_Low =>
            declare
               Now : constant P.AFRL_Register := P.AFRL;
            begin
               Value := To_Word (Now);
            end;
         when Function_High =>
            declare
               Now : constant P.AFRH_Register := P.AFRH;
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

end STM32_HAL.Port_A;
