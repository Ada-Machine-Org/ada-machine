--  SPDX-License-Identifier: Apache-2.0
--
--  The smallest demo: text over USART0, with nothing but the registers. It is
--  here to show that the tools, the packages and the runtime work together.
--
--  Registers: data sheet of the ATmega1284P, chapter "USART"

with AVR_PAC.USART;
with HAL;
with HAL.Text;

procedure Hello is
   package U renames AVR_PAC.USART.USART0;

   Clock   : constant := 16_000_000;
   Baud    : constant := 38_400;
   Divider : constant := (Clock + 8 * Baud) / (16 * Baud) - 1;
   --  Rounded
   Rate    : constant AVR_PAC.USART.UBRR_Register :=
     (UBRR => Divider, others => <>);
   --  In a constant: assigned to the register itself, the compiler would write
   --  the aggregate in several steps, and the low byte before the end

   procedure Write (Data : HAL.Storage_Array) is
   begin
      for Element of Data loop
         while not U.UCSRA.UDRE loop
            null;
         end loop;
         U.UDR := AVR_PAC.Bits_8 (Element);
      end loop;
   end Write;

   package Output is new HAL.Text (Write);

begin
   U.UBRR := Rate;
   --  8 bits, no parity, one stop bit
   U.UCSRC := (UCSZ => 3, others => <>);
   U.UCSRB := (TXEN => True, others => <>);
   Output.Put_Line ("hello from registers of USART0");
end Hello;
