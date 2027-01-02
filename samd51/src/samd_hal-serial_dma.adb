--  SPDX-License-Identifier: Apache-2.0
--
with SAMD_PAC;
with System.Storage_Elements;

package body SAMD_HAL.Serial_DMA
  with SPARK_Mode
is
   procedure Get_Register (Address : out SAMD_PAC.Bits_32)
   with Global => null, Always_Terminates;

   procedure Get_Register (Address : out SAMD_PAC.Bits_32)
   with SPARK_Mode => Off
   --  SPARK has no attribute Address outside of an aspect, and the package has
   --  no constant for the address of a register
   is
   begin
      Address :=
        SAMD_PAC.Bits_32
          (System.Storage_Elements.To_Integer (U.USART_INT_DATA'Address));
   end Get_Register;

   procedure Write (Data : HAL.Storage_Array; Status : out HAL.Bus_Status) is
      Register : SAMD_PAC.Bits_32;
   begin
      Get_Register (Register);
      SAMD_HAL.DMA.Send (Channel, Data, Register, Trigger, Status);
   end Write;

end SAMD_HAL.Serial_DMA;
