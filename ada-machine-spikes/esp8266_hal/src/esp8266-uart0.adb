--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with ESP8266_PAC.UART0;  use ESP8266_PAC.UART0;
with ESP8266_PAC.IO_MUX; use ESP8266_PAC.IO_MUX;
with Interfaces;         use Interfaces;

package body ESP8266.UART0
  with SPARK_Mode
is
   use Machine.UART;

   Clock_Hz : constant := 80_000_000;

   Errors : constant Unsigned_32 :=
     UART_INT_FRM_ERR or UART_INT_PARITY_ERR or UART_INT_RXFIFO_OVF;

   procedure Enable (Cfg : Config := (others => <>)) is
      Baud   : constant Unsigned_32 := Unsigned_32 (Cfg.Baud_Hz);
      Frame_Format : constant Unsigned_32 :=
        UART_CONF0_BIT_NUM_8 or UART_CONF0_STOP_BIT_1;
      TX_Pad : constant Unsigned_32 := Pads (U0TXD);    --  read alone
      RX_Pad : constant Unsigned_32 := Pads (U0RXD);    --  (RM 7.1.3(9))
   begin
      UART_CLKDIV := (Clock_Hz + Baud / 2) / Baud;
      --  The FIFO resets are pulses.
      UART_CONF0 := Frame_Format or UART_CONF0_RXFIFO_RST
                    or UART_CONF0_TXFIFO_RST;
      UART_CONF0 := Frame_Format;
      UART_INT_CLR := Errors;
      Pads (U0TXD) := (TX_Pad and not (FUNC_MASK or PULLUP))
                      or Shift_Left (FUNC_UART0, FUNC_SHIFT);
      Pads (U0RXD) := (RX_Pad and not FUNC_MASK)
                      or Shift_Left (FUNC_UART0, FUNC_SHIFT) or PULLUP;
   end Enable;

   function Is_Tx_Ready return Boolean is
      Status_Now : constant Unsigned_32 := UART_STATUS;
   begin
      return (Shift_Right (Status_Now, UART_STATUS_TXFIFO_CNT_SHIFT)
              and UART_STATUS_CNT_MASK) < UART_FIFO_DEPTH;
   end Is_Tx_Ready;

   procedure Put_Frame (Data : Frame) is
   begin
      UART_FIFO := Unsigned_32 (Data);
   end Put_Frame;

   function Is_Rx_Ready return Boolean is
      Status_Now : constant Unsigned_32 := UART_STATUS;
   begin
      return (Shift_Right (Status_Now, UART_STATUS_RXFIFO_CNT_SHIFT)
              and UART_STATUS_CNT_MASK) > 0;
   end Is_Rx_Ready;

   function Map_Error (Raw : Unsigned_32) return Machine.UART.Line_Status is
     (if (Raw and UART_INT_FRM_ERR) /= 0 then Framing_Error
      elsif (Raw and UART_INT_PARITY_ERR) /= 0 then Parity_Error
      elsif (Raw and UART_INT_RXFIFO_OVF) /= 0 then Overrun
      else Machine.UART.Ok);

   procedure Get_Frame (Data : out Frame;
                        Status : in out Machine.UART.Line_Status)
   is
      Raw      : Unsigned_32;
      Fifo_Now : Unsigned_32;
   begin
      Data := 0;
      if Status /= Machine.UART.Ok then
         return;                              --  chained: skip if pending
      end if;
      Raw    := UART_INT_RAW;
      Status := Map_Error (Raw);
      if Status = Machine.UART.Ok then
         Fifo_Now := UART_FIFO;
         Data     := Frame (Fifo_Now and 16#FF#);
      else
         UART_INT_CLR := Raw and Errors;
      end if;
   end Get_Frame;

end ESP8266.UART0;
