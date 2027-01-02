--  SPDX-License-Identifier: Apache-2.0

with RP_HAL.Resets;

package body RP_HAL.Serial
  with SPARK_Mode
is
   use RP_PAC;

   ---------------
   -- Configure --
   ---------------

   procedure Configure (Clock, Baud : Positive_Hertz) is
      --  Chapter 4.2.7.1: the divider is Clock / (16 * Baud), with 6 bits after
      --  the point
      Divider  : Hertz := (Clock / 16) / Baud;
      Rest     : constant Hertz := Clock - 16 * (Divider * Baud);
      Fraction : Hertz := (Rest * 4 + Baud / 2) / Baud;
   begin
      if Fraction >= 64 then
         Fraction := 0;
         Divider := Divider + 1;
      end if;

      Resets.Restart (if Number = 0 then Resets.UART0 else Resets.UART1);

      U.UARTIBRD := (BAUD_DIVINT => Bits_16 (Divider), others => <>);
      U.UARTFBRD := (BAUD_DIVFRAC => Bits_6 (Fraction), others => <>);
      --  The divider counts only after a write to this one
      U.UARTLCR_H := (WLEN => 3, FEN => True, others => <>);
      U.UARTCR := (UARTEN => True, TXE => True, RXE => True, others => <>);
   end Configure;

   ------------------
   -- Connect_Pins --
   ------------------

   procedure Connect_Pins (TX, RX : Pins.Pin_Number) is
   begin
      Pins.Connect (TX, Pins.UART);
      --  The line is high while nobody sends: an open pin must not look like a
      --  start bit
      Pins.Connect (RX, Pins.UART, Pins.Up);
   end Connect_Pins;

   -----------
   -- Write --
   -----------

   procedure Write (Item : Storage_Element) is
   begin
      loop
         declare
            Flags : constant UART.UARTFR_Register := U.UARTFR;
         begin
            exit when not Flags.TXFF;
         end;
      end loop;
      U.UARTDR := (DATA => Bits_8 (Item), others => <>);
   end Write;

   procedure Write (Data : Storage_Array) is
   begin
      for Item of Data loop
         Write (Item);
      end loop;
   end Write;

   ----------
   -- Read --
   ----------

   procedure Read (Item : out Storage_Element; Available : out Boolean) is
      Flags : constant UART.UARTFR_Register := U.UARTFR;
   begin
      Item := 0;
      Available := False;
      if not Flags.RXFE then
         declare
            --  The errors belong to this byte, so it is one access for both
            Data : constant UART.UARTDR_Register := U.UARTDR;
         begin
            Item := Storage_Element (Data.DATA);
            Available := not (Data.FE or Data.PE or Data.BE);
         end;
      end if;
   end Read;

   -----------
   -- Flush --
   -----------

   procedure Flush is
   begin
      loop
         declare
            Flags : constant UART.UARTFR_Register := U.UARTFR;
         begin
            --  BUSY goes on until the stop bit is sent, TXFE does not
            exit when not Flags.BUSY;
         end;
      end loop;
   end Flush;

end RP_HAL.Serial;
