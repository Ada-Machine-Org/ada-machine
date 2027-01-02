--  SPDX-License-Identifier: Apache-2.0
--
package body AVR_HAL.Mega0_Serial
  with SPARK_Mode
is

   procedure Configure (Clock : Clock_Hertz; Baud : Baud_Rate) is
   begin
      U.BAUD := AVR_PAC.Bits_16 (Divider (Clock, Baud));
      --  After a reset, CTRLC has 8 bits, no parity, one stop bit
      U.CTRLC := (others => <>);
      U.CTRLB := (TXEN => True, RXEN => True, others => <>);
   end Configure;

   procedure Write (Item : HAL.Storage_Element) is
   begin
      loop
         declare
            State : constant AVR_PAC.USART.STATUS_Register := U.STATUS;
         begin
            exit when State.DREIF;
         end;
      end loop;
      U.TXDATAL := AVR_PAC.Bits_8 (Item);
   end Write;

   procedure Write (Data : HAL.Storage_Array) is
   begin
      for Element of Data loop
         Write (Element);
      end loop;
   end Write;

   procedure Read
     (Item : out HAL.Storage_Element; Found, Damaged : out Boolean)
   is
      --  Reading RXDATAL takes the byte out of the buffer, so first the other
      State : constant AVR_PAC.USART.RXDATAH_Register := U.RXDATAH;
      Byte  : AVR_PAC.Bits_8;
   begin
      Found := State.RXCIF;
      Damaged := State.RXCIF and then (State.FERR or else State.BUFOVF);
      if State.RXCIF then
         Byte := U.RXDATAL;
         Item := HAL.Storage_Element (Byte);
      else
         Item := 0;
      end if;
   end Read;

end AVR_HAL.Mega0_Serial;
