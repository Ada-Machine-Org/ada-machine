--  SPDX-License-Identifier: Apache-2.0
--
--  A UART without interrupts: 8 bits, no parity, 1 stop bit, and both FIFOs on.
--  Chapter 4.2.

with HAL;             use HAL;
with RP_HAL.Pins;
with RP_PAC.Interrupts;
with RP_PAC.UART;

generic
   with package U is new RP_PAC.UART.Instance (<>);
package RP_HAL.Serial
  with SPARK_Mode
is
   Number : constant Unit_Number :=
     (if U.Interrupt = RP_PAC.Interrupts.UART0_IRQ then 0 else 1);
   --  The number of its interrupt tells which one U is
   function Is_Possible (Clock, Baud : Positive_Hertz) return Boolean
   is (Clock <= Max_Clock
       and then Baud <= Clock / 16
       and then (Clock / 16) / Baud < 65_535);

   procedure Configure (Clock, Baud : Positive_Hertz)
   with Pre => Is_Possible (Clock, Baud);
   --  Clock is that of clk_peri; the runtime sets it to that of the processor.
   --  Connect the pins after this.

   procedure Connect_Pins (TX, RX : Pins.Pin_Number)
   with
     Pre =>
       Pins.Is_UART_TX (TX)
       and then Pins.UART_Of (TX) = Number
       and then Pins.Is_UART_RX (RX)
       and then Pins.UART_Of (RX) = Number;

   procedure Write (Item : Storage_Element);
   procedure Write (Data : Storage_Array);
   --  Waits while the FIFO is full. Without flow control it always has room
   --  again after the time of one byte, so there is no limit.

   procedure Read (Item : out Storage_Element; Available : out Boolean);
   --  Does not wait. Not Available also means a byte that came with an error
   --  on the line: this byte is lost.

   procedure Flush;
   --  Waits until the last stop bit is on the line

end RP_HAL.Serial;
