--  SPDX-License-Identifier: Apache-2.0
--
with SAMD_HAL.SERCOM_Data;
with SAMD_PAC;

package body SAMD_HAL.Serial
  with SPARK_Mode
is
   use SAMD_PAC.SERCOM;
   use type HAL.Bus_Status;

   package Data_Register is new SAMD_HAL.SERCOM_Data (U);

   procedure Wait_Synchronized (Status : out HAL.Bus_Status)
   with Post => Status in HAL.Ok | HAL.Timeout;
   --  Until the SERCOM has taken over what was written (chapter 34.6.6)

   procedure Wait_Synchronized (Status : out HAL.Bus_Status) is
   begin
      for Poll in 1 .. Poll_Limit loop
         declare
            Busy : constant USART_INT_SYNCBUSY_Register :=
              U.USART_INT_SYNCBUSY;
         begin
            if not (Busy.SWRST or Busy.ENABLE or Busy.CTRLB) then
               Status := HAL.Ok;
               return;
            end if;
         end;
      end loop;
      Status := HAL.Timeout;
   end Wait_Synchronized;

   procedure Configure
     (Clock, Baud : HAL.Positive_Hertz; Status : out HAL.Bus_Status)
   is
      pragma Assert (16 * Baud <= Clock);
      pragma Assert (8 * (2 * Baud) <= Clock + Baud);

      subtype Eighths is HAL.Hertz range 8 .. 65_535;

      Steps   : constant Eighths := Divider (Clock, Baud);
      Control : USART_INT_CTRLA_Register;
   begin
      --  A reset that still waits for the clock must not be disturbed
      Wait_Synchronized (Status);
      if Status /= HAL.Ok then
         return;
      end if;
      U.USART_INT_CTRLA := (SWRST => True, others => <>);
      Wait_Synchronized (Status);
      if Status /= HAL.Ok then
         return;
      end if;

      Control :=
        (MODE   => MODE_USART_INT_CLK,
         SAMPR  => SAMPR_SAMPR_16X_FRACTIONAL,
         TXPO   => Transmit_Pads,
         RXPO   => Receive_Pad,
         DORD   => LSB,
         others => <>);
      U.USART_INT_CTRLA := Control;
      U.USART_INT_BAUD_FRAC_MODE :=
        (BAUD => SAMD_PAC.Bits_13 (Steps / 8),
         FP   => SAMD_PAC.Bits_3 (Steps mod 8));
      U.USART_INT_CTRLB := (TXEN => True, RXEN => True, others => <>);

      --  These registers can only be written while ENABLE is not set
      Control.ENABLE := True;
      U.USART_INT_CTRLA := Control;
      Wait_Synchronized (Status);
   end Configure;

   procedure Write (Item : HAL.Storage_Element) is
   begin
      loop
         declare
            Flags : constant USART_INT_INTFLAG_Register := U.USART_INT_INTFLAG;
         begin
            exit when Flags.DRE;
         end;
      end loop;
      Data_Register.Put_USART (Item);
   end Write;

   procedure Write (Data : HAL.Storage_Array) is
   begin
      for Element of Data loop
         Write (Element);
      end loop;
   end Write;

   procedure Flush is
   begin
      loop
         declare
            Flags : constant USART_INT_INTFLAG_Register := U.USART_INT_INTFLAG;
         begin
            exit when Flags.TXC;
         end;
      end loop;
   end Flush;

   procedure Read (Item : out HAL.Storage_Element; Available : out Boolean) is
      Flags  : constant USART_INT_INTFLAG_Register := U.USART_INT_INTFLAG;
      Errors : USART_INT_STATUS_Register;
   begin
      Item := 0;
      Available := False;
      if Flags.RXC then
         --  The error bits belong to the byte that is read next
         Errors := U.USART_INT_STATUS;
         Data_Register.Get_USART (Item);
         if Errors.FERR or Errors.BUFOVF then
            U.USART_INT_STATUS :=
              (FERR => True, BUFOVF => True, others => <>);
         end if;
         Available := not Errors.FERR;
      end if;
   end Read;

end SAMD_HAL.Serial;
