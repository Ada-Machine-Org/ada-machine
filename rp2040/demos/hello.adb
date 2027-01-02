--  SPDX-License-Identifier: Apache-2.0
--
--  The smallest demo: text over UART0, with nothing but the registers. It is
--  here to show that the tools, the packages and the runtime work together.
--
--  Registers: RP2040 datasheet, chapters 2.14 (resets), 2.19 (GPIO), 4.2
--  (UART). The transmitter is at GPIO 0, as on the Raspberry Pi Pico.

with Ada.Text_IO;
with HAL;
with HAL.Text;
with RP_PAC.IO_BANK0;
with RP_PAC.RESETS;
with RP_PAC.UART;

procedure Hello
  with SPARK_Mode
is
   package U renames RP_PAC.UART.UART0;

   Clock : constant := 125_000_000;
   --  clk_peri, which the runtime sets to the clock of the processor
   Baud  : constant := 115_200;

   Divider    : constant := (Clock * 4 + Baud / 2) / Baud;
   --  In steps of 1/64, rounded
   Whole_Part : constant := Divider / 64;
   Fraction   : constant := Divider mod 64;

   procedure Start is
      Reset : RP_PAC.RESETS.RESET_Register := RP_PAC.RESETS.RESET;
   begin
      Reset.uart0 := False;
      Reset.io_bank0 := False;
      Reset.pads_bank0 := False;
      RP_PAC.RESETS.RESET := Reset;
      loop
         declare
            Done : constant RP_PAC.RESETS.RESET_DONE_Register :=
              RP_PAC.RESETS.RESET_DONE;
         begin
            exit when Done.uart0 and Done.io_bank0 and Done.pads_bank0;
         end;
      end loop;

      U.UARTIBRD := (BAUD_DIVINT => Whole_Part, others => <>);
      U.UARTFBRD := (BAUD_DIVFRAC => Fraction, others => <>);
      --  Writing this one makes the divider valid
      U.UARTLCR_H := (WLEN => 3, FEN => True, others => <>);
      U.UARTCR := (UARTEN => True, TXE => True, others => <>);
      RP_PAC.IO_BANK0.GPIO0_CTRL :=
        (FUNCSEL => RP_PAC.IO_BANK0.FUNCSEL_uart0_tx, others => <>);
   end Start;

   procedure Write (Data : HAL.Storage_Array) is
   begin
      for Element of Data loop
         loop
            --  A volatile record: SPARK wants a copy of it
            declare
               Flags : constant RP_PAC.UART.UARTFR_Register := U.UARTFR;
            begin
               exit when not Flags.TXFF;
            end;
         end loop;
         U.UARTDR := (DATA => RP_PAC.Bits_8 (Element), others => <>);
      end loop;
   end Write;

   package Output is new HAL.Text (Write);

begin
   Start;
   Output.Put_Line ("hello from registers of UART0");
   Ada.Text_IO.Put_Line ("DONE");
end Hello;
