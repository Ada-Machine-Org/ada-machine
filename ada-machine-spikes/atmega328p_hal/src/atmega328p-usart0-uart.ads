--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  atmega328p-usart0-uart.ads -- USART0 as asynchronous UART (8N1), the
--  interface spike 2 logs through. Mirrors atmega328p-spi.ads (Global/Post
--  contracts beyond the §6.2 literal excerpt for the same reasons as that
--  package and RP2040.UART0). Tier A guards: see the parent.
with Machine, Machine.UART;
use type Machine.UART.Line_Status;  --  for the Post contract's "="/"/="
with Interfaces;
with ATmega328P_HAL_Config;
with ATmega328P_PAC.USART0;

package ATmega328P.USART0.UART
  with Preelaborate, SPARK_Mode
is
   type Frame is mod 2**8;

   --  Configuration: ATmega-specific (D8) -- TX/RX pins are fixed
   --  (PD1/PD0), only the baud rate varies. Not part of the portable
   --  contract. Unsigned_32, not Positive: AVR's Standard.Integer is
   --  16 bits, too narrow for the upper end of this range.
   --  Below Slowest, the divider does not fit the 12 bits of UBRR0.
   Slowest : constant := ATmega328P_HAL_Config.F_CPU / (16 * 4_096) + 1;
   Fastest : constant := 115_200;
   pragma Compile_Time_Error
     (ATmega328P_HAL_Config.F_CPU < 16 * Fastest,
      "F_CPU is too low for 115200 baud");
   subtype Baud_Rate is Interfaces.Unsigned_32 range Slowest .. Fastest;
   type Config is record
      Baud_Hz : Baud_Rate := 9_600;
   end record;

   --  Is this interface the one the hardware runs? Mode select = UART and
   --  transmitter or receiver on. A volatile read, no RAM mirror.
   function Is_Active return Boolean
     with Volatile_Function,
          Global => (Input => (ATmega328P_PAC.USART0.UCSR0B,
                               ATmega328P_PAC.USART0.UCSR0C));

   procedure Enable (Cfg : Config := (others => <>))
     with Pre    => Active = Off,                    --  Tier A (§8.6)
          Post   => Active = Async_UART,
          Global => (Output => (ATmega328P_PAC.USART0.UCSR0A,
                                ATmega328P_PAC.USART0.UCSR0B,
                                ATmega328P_PAC.USART0.UCSR0C,
                                ATmega328P_PAC.USART0.UBRR0L,
                                ATmega328P_PAC.USART0.UBRR0H),
                     In_Out => Active);

   --  Never-blocking data phase (§6.2). No Tier A precondition here: the
   --  data phase is reached through generic adapters (Machine.Blocking.
   --  Log_Sink over Machine.UART.Generic_Port), which cannot see this
   --  package's ghost Active, so a "Pre => Active = Async_UART" could never
   --  be proved at their call sites (checked: 7 unprovable calls in
   --  spike2_avr's log sink). Exclusion is proved at Enable instead.
   --  No FIFO: UDR0 is double-buffered
   --  on TX, single-buffered on RX (Appendix B's depth-1-FIFO pattern,
   --  same as ATmega328P.SPI/soon-TWI). Volatile_Function on Is_Tx_Ready/
   --  Is_Rx_Ready for the same reason as ATmega328P.SPI's Can_Push/Can_Pop.
   function  Is_Tx_Ready return Boolean
     with Inline_Always, Volatile_Function,
          Global => (Input => ATmega328P_PAC.USART0.UCSR0A);

   procedure Put_Frame (Data : Frame)
     with Inline_Always,                  --  clear TXC0, UDR0 := Data
          Global => (Output => (ATmega328P_PAC.USART0.UCSR0A,
                                ATmega328P_PAC.USART0.UDR0));

   function  Is_Rx_Ready return Boolean
     with Inline_Always, Volatile_Function,
          Global => (Input => ATmega328P_PAC.USART0.UCSR0A);

   procedure Get_Frame (Data : out Frame;
                        Status : in out Machine.UART.Line_Status)
     with Inline_Always,
          Global => (Input => (ATmega328P_PAC.USART0.UCSR0A,
                                ATmega328P_PAC.USART0.UDR0)),
          Post => (if Status'Old /= Machine.UART.Ok
                   then Status = Status'Old and Data = 0);

end ATmega328P.USART0.UART;
