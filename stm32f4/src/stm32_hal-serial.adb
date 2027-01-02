--  SPDX-License-Identifier: Apache-2.0
--
with STM32_HAL.Clocks;

package body STM32_HAL.Serial
  with SPARK_Mode
is
   use STM32_PAC.USART;
   use type STM32_PAC.Bits_9;

   procedure Enable_Clock is new Clocks.Enable_USART (U);

   ---------------
   -- Configure --
   ---------------

   procedure Configure (Clock, Baud : HAL.Positive_Hertz) is
      Steps : constant HAL.Hertz := Divider (Clock, Baud);
   begin
      Enable_Clock;
      U.CR1 := (others => <>);
      U.BRR :=
        (DIV_Mantissa => STM32_PAC.Bits_12 (Steps / 16),
         DIV_Fraction => STM32_PAC.Bits_4 (Steps mod 16));
      U.CR2 := (STOP => Stop1, others => <>);
      U.CR3 := (others => <>);
      U.CR1 := (UE => Enabled, TE => Enabled, RE => Enabled, others => <>);
   end Configure;

   -----------
   -- Write --
   -----------

   procedure Write (Item : HAL.Storage_Element) is
      Flags : SR_Register;
   begin
      loop
         Flags := U.SR;
         exit when Flags.TXE = TxEmpty;
      end loop;
      U.DR := (DR => STM32_PAC.Bits_9 (Item), others => <>);
   end Write;

   procedure Write (Data : HAL.Storage_Array) is
   begin
      for Item of Data loop
         Write (Item);
      end loop;
   end Write;

   -----------
   -- Flush --
   -----------

   procedure Flush is
      Flags : SR_Register;
   begin
      loop
         Flags := U.SR;
         exit when Flags.TC;
      end loop;
   end Flush;

   ----------
   -- Read --
   ----------

   procedure Read (Item : out HAL.Storage_Element; Success : out Boolean) is
      Flags : constant SR_Register := U.SR;
      Data  : DR_Register;
   begin
      Success := Flags.RXNE;
      Item := 0;
      if Success then
         --  Reading DR after SR also clears the error flags
         Data := U.DR;
         Item := HAL.Storage_Element (Data.DR mod 2**8);
      end if;
   end Read;

end STM32_HAL.Serial;
