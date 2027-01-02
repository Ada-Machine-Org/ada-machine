--  SPDX-License-Identifier: Apache-2.0

with RP_HAL.DMA_Memory;
with RP_PAC.DMA;
with RP_PAC.Interrupts;
with System.Storage_Elements;

package body RP_HAL.SPI_DMA
  with SPARK_Mode
is
   First : constant Boolean := U.Interrupt = RP_PAC.Interrupts.SPI0_IRQ;

   --------------
   -- Transfer --
   --------------

   pragma
     Warnings
       (Off,
        "formal parameter ""Data_In"" is read but never assigned",
        Reason => "the DMA writes it");

   procedure Transfer
     (Data_Out : Storage_Array;
      Data_In  : out Storage_Array;
      Status   : out Bus_Status)
   with SPARK_Mode => Off
   --  SPARK sees nobody who writes Data_In: the chip does it. And it has no
   --  address for SSPDR
   is
      Data_Register : constant RP_PAC.Bits_32 :=
        RP_PAC.Bits_32 (System.Storage_Elements.To_Integer (U.SSPDR'Address));
      Out_First     : RP_PAC.Bits_32;
      In_First      : RP_PAC.Bits_32;
      Sent          : Bus_Status;
   begin
      DMA_Memory.Get_Address (Data_Out, Out_First);
      DMA_Memory.Get_Address (Data_In, In_First);
      U.SSPDMACR := (RXDMAE => True, TXDMAE => True, others => <>);

      --  The receiver first: the FIFO takes only 8 bytes
      Receiver.Start
        (From      => Data_Register,
         To        => In_First,
         Length    => Data_In'Length,
         Step_From => False,
         Step_To   => True,
         Pace      =>
           (if First
            then RP_PAC.DMA.TREQ_SEL_SPI0_RX
            else RP_PAC.DMA.TREQ_SEL_SPI1_RX));
      Sender.Start
        (From      => Out_First,
         To        => Data_Register,
         Length    => Data_Out'Length,
         Step_From => True,
         Step_To   => False,
         Pace      =>
           (if First
            then RP_PAC.DMA.TREQ_SEL_SPI0_TX
            else RP_PAC.DMA.TREQ_SEL_SPI1_TX));

      Sender.Wait (Sent);
      Receiver.Wait (Status);
      if Status = Ok then
         Status := Sent;
      end if;
      U.SSPDMACR := (others => <>);

      --  All bytes are there, but the clock has half a period to go
      if Status = Ok then
         Status := Timeout;
         for Poll in 1 .. Max_Polls loop
            if not U.SSPSR.BSY then
               Status := Ok;
               exit;
            end if;
         end loop;
      end if;
   end Transfer;

end RP_HAL.SPI_DMA;
