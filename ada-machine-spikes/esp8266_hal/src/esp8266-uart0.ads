--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  ESP8266.UART0 -- the L2 UART, in the shape of ESP32C3.UART0. Its pins are
--  fixed: TX is GPIO1, RX is GPIO3 (the chip can also move it to GPIO15 and
--  GPIO13, which is not supported here). They carry 3.3 V.
--
--  The clock is the 80 MHz of the bus, which the runtime has set up. Before
--  that, the boot loader in the ROM writes some lines here itself; with a
--  26 MHz crystal they have 74880 baud (TRM 11.1).
with Machine, Machine.UART;
use type Machine.UART.Line_Status;  --  for the Post contract's "="/"/="
use type Machine.Byte;               --  for Get_Frame's postcondition
with ESP8266_PAC.UART0, ESP8266_PAC.IO_MUX;

package ESP8266.UART0
  with Preelaborate, SPARK_Mode
is
   type Frame is mod 2**8;

   --  8 data bits, no parity, 1 stop bit. The range is the one of TRM 11.3.1;
   --  the divider would reach down to 77 baud.
   type Config is record
      Baud_Hz : Machine.Hertz range 300 .. 4_608_000 := 115_200;
   end record;

   --  Drops what is in the FIFOs, the rest of the boot loader's text
   --  included. The input gets the pull-up, so that it is quiet with nothing
   --  connected.
   procedure Enable (Cfg : Config := (others => <>))
     with Global => (Output => (ESP8266_PAC.UART0.UART_CLKDIV,
                                ESP8266_PAC.UART0.UART_CONF0,
                                ESP8266_PAC.UART0.UART_INT_CLR),
                     In_Out => ESP8266_PAC.IO_MUX.Pads);

   --  Never-blocking data phase (§6.2).
   function  Is_Tx_Ready return Boolean
     with Inline_Always, Volatile_Function,
          Global => (Input => ESP8266_PAC.UART0.UART_STATUS);

   procedure Put_Frame (Data : Frame)
     with Inline_Always,
          Global => (Output => ESP8266_PAC.UART0.UART_FIFO);

   function  Is_Rx_Ready return Boolean
     with Inline_Always, Volatile_Function,
          Global => (Input => ESP8266_PAC.UART0.UART_STATUS);

   --  The chip does not say which byte a line error belongs to: the error is
   --  reported once, instead of a byte, and the byte stays in the FIFO.
   procedure Get_Frame (Data : out Frame;
                        Status : in out Machine.UART.Line_Status)
     with Inline_Always,
          Global => (Input  => (ESP8266_PAC.UART0.UART_INT_RAW,
                                ESP8266_PAC.UART0.UART_FIFO),
                     In_Out => ESP8266_PAC.UART0.UART_INT_CLR),
          Post => (if Status'Old /= Machine.UART.Ok
                   then Status = Status'Old and then Data = 0);

end ESP8266.UART0;
