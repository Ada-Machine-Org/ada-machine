--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  ESP8266 UART0, base 0x6000_0000.
--  Source: SDK uart_register.h; TRM appendix 3 and 11.2 (FIFO of 128 bytes
--  in each direction). The clock is that of the bus, 80 MHz (SDK
--  eagle_soc.h, UART_CLK_FREQ = APB_CLK_FREQ), once the PLL runs; the boot
--  loader in the ROM leaves it at 52 MHz with the usual 26 MHz crystal.
with System;
with System.Storage_Elements; use System.Storage_Elements;
with Interfaces; use Interfaces;

package ESP8266_PAC.UART0
  with Preelaborate, SPARK_Mode
is
   Base : constant System.Address := System'To_Address (16#6000_0000#);

   --  Writing puts a byte into the TX FIFO, reading takes one from the RX
   --  FIFO.
   UART_FIFO : Unsigned_32
     with Import, Volatile, Async_Readers, Async_Writers,
          Effective_Reads => True, Effective_Writes => True,
          Address => Base + 16#00#;

   --  Line errors since they were last cleared. There is no error mark per
   --  byte in the FIFO.
   UART_INT_RAW : Unsigned_32
     with Import, Volatile, Async_Writers, Effective_Writes => False,
          Address => Base + 16#04#;
   UART_INT_CLR : Unsigned_32
     with Import, Volatile, Async_Readers, Effective_Writes => True,
          Address => Base + 16#10#;
   UART_INT_PARITY_ERR : constant := 2#1# * 2**2;
   UART_INT_FRM_ERR    : constant := 2#1# * 2**3;
   UART_INT_RXFIFO_OVF : constant := 2#1# * 2**4;

   --  Baud rate = clock / CLKDIV, 20 bits, no fraction.
   UART_CLKDIV : Unsigned_32
     with Import, Volatile, Async_Readers, Async_Writers,
          Address => Base + 16#14#;
   UART_CLKDIV_MAX : constant := 2**20 - 1;

   UART_STATUS : Unsigned_32
     with Import, Volatile, Async_Writers, Effective_Writes => False,
          Address => Base + 16#1C#;
   UART_STATUS_TXFIFO_CNT_SHIFT : constant := 16;
   UART_STATUS_RXFIFO_CNT_SHIFT : constant := 0;
   UART_STATUS_CNT_MASK         : constant := 16#FF#;
   UART_FIFO_DEPTH              : constant := 128;

   UART_CONF0 : Unsigned_32
     with Import, Volatile, Async_Readers, Async_Writers,
          Address => Base + 16#20#;
   UART_CONF0_BIT_NUM_8  : constant := 2#11# * 2**2;
   UART_CONF0_STOP_BIT_1 : constant := 2#01# * 2**4;
   UART_CONF0_RXFIFO_RST : constant := 2#1# * 2**17;
   UART_CONF0_TXFIFO_RST : constant := 2#1# * 2**18;

end ESP8266_PAC.UART0;
