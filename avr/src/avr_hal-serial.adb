--  SPDX-License-Identifier: Apache-2.0
--
package body AVR_HAL.Serial
  with SPARK_Mode
is

   Written : Boolean := False;
   --  Whether a byte was sent: before, TXC does not become set

   procedure Configure
     (Clock : Clock_Hertz; Baud : Baud_Rate; Double_Speed : Boolean := False)
   is
      --  In a constant: the register has two bytes, and only from a constant or
      --  a variable the compiler writes the high one first. The low one starts
      --  the new baud rate.
      Rate : constant AVR_PAC.USART.UBRR_Register :=
        (UBRR   =>
           AVR_PAC.Bits_12 (Divider (Clock, Baud, Double_Speed) - 1),
         others => <>);
   begin
      U.UBRR := Rate;
      U.UCSRA := (U2X => Double_Speed, others => <>);
      --  UCSZ = 3: 8 bits
      U.UCSRC := (UCSZ => 3, others => <>);
      U.UCSRB := (TXEN => True, RXEN => True, others => <>);
   end Configure;

   procedure Write (Item : HAL.Storage_Element) is
   begin
      loop
         declare
            State : constant AVR_PAC.USART.UCSRA_Register := U.UCSRA;
         begin
            if State.UDRE then
               --  Writing 1 clears TXC. FE, DOR and UPE must be written as 0,
               --  so this is no change of one component.
               U.UCSRA :=
                 (TXC    => True,
                  U2X    => State.U2X,
                  MPCM   => State.MPCM,
                  others => <>);
               exit;
            end if;
         end;
      end loop;
      U.UDR := AVR_PAC.Bits_8 (Item);
      Written := True;
   end Write;

   procedure Write (Data : HAL.Storage_Array) is
   begin
      for Element of Data loop
         Write (Element);
      end loop;
   end Write;

   procedure Flush is
   begin
      if Written then
         loop
            declare
               State : constant AVR_PAC.USART.UCSRA_Register := U.UCSRA;
            begin
               exit when State.TXC;
            end;
         end loop;
      end if;
   end Flush;

   procedure Read
     (Item : out HAL.Storage_Element; Found, Damaged : out Boolean)
   is
      --  Reading UDR takes the byte out of the buffer, and FE and DOR belong to
      --  the byte that is at its front: so first this register
      State : constant AVR_PAC.USART.UCSRA_Register := U.UCSRA;
      Byte  : AVR_PAC.Bits_8;
   begin
      Found := State.RXC;
      Damaged := State.RXC and then (State.FE or else State.DOR);
      if State.RXC then
         Byte := U.UDR;
         Item := HAL.Storage_Element (Byte);
      else
         Item := 0;
      end if;
   end Read;

end AVR_HAL.Serial;
