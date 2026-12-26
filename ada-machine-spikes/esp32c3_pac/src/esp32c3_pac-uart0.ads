--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  ESP32-C3 UART0, base 0x6000_0000 (DR_REG_UART_BASE). Curated to what
--  esp32c3_hal needs for a polled byte-at-a-time data phase (§6.2),
--  same curation policy as ESP32C3_PAC.SPI2: only the registers/bits the
--  L2 body actually programs are named, everything else stays at its
--  reset default. Offsets and bit positions checked against esp-idf v5.5's
--  soc/esp32c3 uart_reg.h. UART0's peripheral clock gate and its
--  IOMUX-default pins (U0TXD=GPIO21, U0RXD=GPIO20) are assumed already
--  enabled, as they are out of ROM-bootloader reset (UART0 is the
--  boot-log/console UART); its clock source is selected explicitly
--  (UART_CLK_CONF).
--  Fixed against that header (issue #9): the FIFO counts were swapped,
--  PARITY_ERR is bit 2 (bit 0 is RXFIFO_FULL), and the fractional divider
--  and UART_CLK_CONF were missing.
with System;
with System.Storage_Elements; use System.Storage_Elements;
with Interfaces; use Interfaces;

package ESP32C3_PAC.UART0
  with Preelaborate, SPARK_Mode
is
   Base : constant System.Address := System'To_Address (16#6000_0000#);

   --  UART_FIFO_REG (0x00) -- data: write pushes the TX FIFO, read pops
   --  the RX FIFO (bits [7:0]); the never-blocking L2 data phase (§6.2).
   UART_FIFO : Unsigned_32
     with Volatile, Async_Readers, Async_Writers,
          Effective_Reads => True, Effective_Writes => True,
          Address => Base + 16#00#;

   --  UART_CLKDIV_REG (0x14) -- CLKDIV_INT [11:0], CLKDIV_FRAG [23:20]
   --  (sixteenths): baud = SCLK / (INT + FRAG / 16).
   UART_CLKDIV : Unsigned_32
     with Volatile, Async_Readers, Async_Writers, Address => Base + 16#14#;

   --  UART_STATUS_REG (0x1C) -- read-only, no side effect: TXFIFO_CNT
   --  [25:16], RXFIFO_CNT [9:0] (Is_Tx_Ready / Is_Rx_Ready, §6.2).
   UART_STATUS : Unsigned_32
     with Volatile, Async_Writers, Effective_Writes => False,
          Address => Base + 16#1C#;
   UART_STATUS_TXFIFO_CNT_SHIFT : constant := 16;      --  [25:16]
   UART_STATUS_TXFIFO_CNT_MASK  : constant := 16#3FF#;
   UART_STATUS_RXFIFO_CNT_SHIFT : constant := 0;       --  [9:0]
   UART_STATUS_RXFIFO_CNT_MASK  : constant := 16#3FF#;
   UART_TXFIFO_DEPTH            : constant := 128;

   --  UART_CONF0_REG (0x20) -- frame format + FIFO reset pulses.
   --  BIT_NUM[3:2] = 11 -> 8 data bits; STOP_BIT_NUM[5:4] = 01 -> 1 stop
   --  bit; PARITY_EN (bit 1) left clear -> no parity.
   UART_CONF0 : Unsigned_32
     with Volatile, Async_Readers, Async_Writers, Address => Base + 16#20#;
   UART_CONF0_BIT_NUM_8   : constant := 2#11# * 2**2;
   UART_CONF0_STOP_BIT_1  : constant := 2#01# * 2**4;
   UART_CONF0_RXFIFO_RST  : constant := 2#1# * 2**17;
   UART_CONF0_TXFIFO_RST  : constant := 2#1# * 2**18;
   UART_CONF0_MEM_CLK_EN  : constant := 2#1# * 2**28;  --  FIFO RAM clock,
                                                        --  reset value 1

   --  RX line-error latch (datasheet 24.4): parity/framing errors raise
   --  the corresponding UART_INT_RAW bit and stay set until cleared via
   --  UART_INT_CLR; there is no per-byte error tag alongside UART_FIFO
   --  the way AVR's UCSR0A/RP2040's UARTDR carry one, so Get_Frame reads
   --  these instead.
   UART_INT_RAW : Unsigned_32
     with Volatile, Async_Writers, Effective_Writes => False,
          Address => Base + 16#04#;
   UART_INT_CLR : Unsigned_32
     with Volatile, Async_Readers, Effective_Writes => True,
          Address => Base + 16#10#;
   UART_INT_PARITY_ERR : constant := 2#1# * 2**2;
   UART_INT_FRM_ERR    : constant := 2#1# * 2**3;
   UART_INT_RXFIFO_OVF  : constant := 2#1# * 2**4;


   --  UART_CLK_CONF_REG (0x78) -- UART core clock: SCLK_SEL [21:20]
   --  (1 = APB 80 MHz, 2 = RC_FAST, 3 = XTAL 40 MHz), SCLK_DIV_NUM [19:12]
   --  (SCLK = source / (DIV_NUM + 1) with DIV_A/DIV_B [11:0] left 0),
   --  SCLK_EN 22, TX_SCLK_EN 24, RX_SCLK_EN 25.
   UART_CLK_CONF : Unsigned_32
     with Volatile, Async_Readers, Async_Writers, Address => Base + 16#78#;
   UART_CLK_CONF_SCLK_SEL_XTAL  : constant := 2#11# * 2**20;
   UART_CLK_CONF_DIV_NUM_SHIFT  : constant := 12;
   UART_CLK_CONF_SCLK_EN        : constant := 2#1# * 2**22;
   UART_CLK_CONF_TX_SCLK_EN     : constant := 2#1# * 2**24;
   UART_CLK_CONF_RX_SCLK_EN     : constant := 2#1# * 2**25;
   UART_CLKDIV_FRAG_SHIFT       : constant := 20;

end ESP32C3_PAC.UART0;
