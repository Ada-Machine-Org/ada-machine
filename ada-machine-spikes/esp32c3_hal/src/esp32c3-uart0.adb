--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with ESP32C3_PAC.UART0; use ESP32C3_PAC.UART0;
with Interfaces; use Interfaces;

package body ESP32C3.UART0
  with SPARK_Mode
is

   use Machine.UART;

   --  The UART core clock is selected here, not assumed: the 40 MHz
   --  crystal (the ESP32-C3's only supported XTAL), whatever the boot ROM
   --  or a previous user left in UART_CLK_CONF. The baud divider follows
   --  esp-idf's uart_ll_set_baudrate: the smallest SCLK pre-divider that
   --  keeps CLKDIV_INT within 12 bits, then INT + FRAG/16.
   Xtal_Hz        : constant := 40_000_000;
   Clkdiv_Int_Max : constant := 4_095;

   procedure Enable (Cfg : Config := (others => <>)) is
      Baud      : constant Unsigned_64 := Unsigned_64 (Cfg.Baud_Hz);
      --  1 .. 256 for 39 baud and up; the Min only states that bound.
      Sclk_Div  : constant Unsigned_64 := Unsigned_64'Min
        (256, (Xtal_Hz + Clkdiv_Int_Max * Baud - 1) / (Clkdiv_Int_Max * Baud));
      Div_16    : constant Unsigned_64 :=          --  sixteenths
        Xtal_Hz * 16 / (Baud * Sclk_Div);
      Frame_Fmt : constant Unsigned_32 :=
        UART_CONF0_MEM_CLK_EN or UART_CONF0_BIT_NUM_8 or UART_CONF0_STOP_BIT_1;
   begin
      UART_CLK_CONF := UART_CLK_CONF_SCLK_SEL_XTAL
                       or Shift_Left (Unsigned_32 (Sclk_Div - 1),
                                      UART_CLK_CONF_DIV_NUM_SHIFT)
                       or UART_CLK_CONF_SCLK_EN
                       or UART_CLK_CONF_TX_SCLK_EN
                       or UART_CLK_CONF_RX_SCLK_EN;
      UART_CLKDIV   := Unsigned_32 (Div_16 / 16)
                       or Shift_Left (Unsigned_32 (Div_16 mod 16),
                                      UART_CLKDIV_FRAG_SHIFT);
      --  The FIFO resets are pulses: set, then clear, or both FIFOs stay
      --  in reset. MEM_CLK_EN (the FIFO RAM clock, reset value 1) is
      --  written explicitly, since these are whole-register writes.
      UART_CONF0 := Frame_Fmt or UART_CONF0_RXFIFO_RST or UART_CONF0_TXFIFO_RST;
      UART_CONF0 := Frame_Fmt;
   end Enable;

   function Is_Tx_Ready return Boolean is
      Status_Now : constant Unsigned_32 := UART_STATUS;
      Tx_Cnt     : constant Unsigned_32 :=
        Shift_Right (Status_Now, UART_STATUS_TXFIFO_CNT_SHIFT)
          and UART_STATUS_TXFIFO_CNT_MASK;
   begin
      return Tx_Cnt < UART_TXFIFO_DEPTH;
   end Is_Tx_Ready;

   procedure Put_Frame (Data : Frame) is
   begin
      UART_FIFO := Unsigned_32 (Data);
   end Put_Frame;

   function Is_Rx_Ready return Boolean is
      Status_Now : constant Unsigned_32 := UART_STATUS;
      Rx_Cnt     : constant Unsigned_32 :=
        Shift_Right (Status_Now, UART_STATUS_RXFIFO_CNT_SHIFT)
          and UART_STATUS_RXFIFO_CNT_MASK;
   begin
      return Rx_Cnt > 0;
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
      Raw    := UART_INT_RAW;                  --  read alone (SPARK RM 7.1.3(9))
      Status := Map_Error (Raw);
      if Status = Machine.UART.Ok then
         Fifo_Now := UART_FIFO;                --  read alone (SPARK RM 7.1.3(9))
         Data     := Frame (Fifo_Now and 16#FF#);
      else
         UART_INT_CLR := Raw;                  --  ack the latched error bits
      end if;
   end Get_Frame;

end ESP32C3.UART0;
