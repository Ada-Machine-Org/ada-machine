--  SPDX-License-Identifier: Apache-2.0
--
--  The signature of a port: what STM32_HAL.Pin needs of it. STM32_HAL.Port_A,
--  STM32_HAL.Port_B and STM32_HAL.Port_C_To_H have an instance.
--
--  Why not STM32_PAC.GPIO.Instance itself: GPIOA and GPIOB have packages of
--  their own, with types of their own, because some of their pins are in use
--  after a reset. So no driver can take all ports. Here a register is a word,
--  and the three packages convert.

with STM32_PAC;

package STM32_HAL.Ports
  with SPARK_Mode, Pure
is

   type Port_Register is
     (Mode,
      Output_Type,
      Speed,
      Pull,
      Input,
      Set_Reset,
      Function_Low,
      Function_High);
   --  MODER, OTYPER, OSPEEDR, PUPDR, IDR, BSRR, AFRL and AFRH

   subtype Changeable is
     Port_Register
   with
     Static_Predicate =>
       Changeable
       in Mode | Output_Type | Speed | Pull | Function_Low | Function_High;

   pragma
     Warnings (Off, "*is not referenced", Reason => "only names for others");

   generic
      with procedure Enable_Clock;
      with procedure Read
        (Register : Port_Register; Value : out STM32_PAC.Bits_32);
      with procedure Write
        (Register : Port_Register; Value : STM32_PAC.Bits_32);
   package Port is
   end Port;

end STM32_HAL.Ports;
