--  SPDX-License-Identifier: Apache-2.0

with RP_PAC.DMA;
with RP_PAC.Interrupts;
with System.Storage_Elements;

package body RP_HAL.Serial_DMA
  with SPARK_Mode
is
   --  rp_pac does not say which request belongs to which UART
   Pace : constant Channel.Request :=
     (if U.Interrupt = RP_PAC.Interrupts.UART0_IRQ
      then RP_PAC.DMA.TREQ_SEL_UART0_TX
      else RP_PAC.DMA.TREQ_SEL_UART1_TX);

   function Data_Register return RP_PAC.Bits_32
   with Global => null;

   function Data_Register return RP_PAC.Bits_32
   is (RP_PAC.Bits_32
         (System.Storage_Elements.To_Integer (U.UARTDR'Address)))
   with SPARK_Mode => Off;
   --  SPARK allows 'Address only to place an object

   procedure Write (Data : Storage_Array; Status : out Bus_Status) is
   begin
      U.UARTDMACR := (TXDMAE => True, others => <>);
      Channel.Send (Data, Data_Register, Pace, Status);
      U.UARTDMACR := (TXDMAE => False, others => <>);
   end Write;

end RP_HAL.Serial_DMA;
