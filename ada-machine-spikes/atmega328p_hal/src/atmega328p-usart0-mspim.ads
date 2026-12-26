--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  atmega328p-usart0-mspim.ads -- USART0 in Master SPI Mode (MSPIM), the
--  second interface of the same peripheral (README §8.6). Its data phase
--  is Machine.SPI.Generic_Master's -- a different class from the UART
--  child, so switching between the two is Tier A only (cross-class: no
--  common Config, status type or driver).
--
--  Pins: XCK0 = PD4 is the clock (output, as master), TXD = PD1 is MOSI,
--  RXD = PD0 is MISO. Chip selects are ordinary GPIOs (§6.1), as for the
--  dedicated SPI.
--
--  Differences from ATmega328P.SPI worth knowing: the transmit side is
--  double-buffered (UDR0 + shift register) and the receive side has two
--  levels, so the data phase may run one byte ahead; there is no
--  slave mode and no mode-fault detection.
with Machine.SPI;
use type Machine.SPI.Bus_Status;   --  for the Post contracts' "="/"/="
use type Machine.Byte;             --  for Pop's postcondition
with Interfaces;
with ATmega328P_PAC.USART0;
with ATmega328P_PAC.Port_D;
with ATmega328P_HAL_Config;

package ATmega328P.USART0.MSPIM
  with Preelaborate, SPARK_Mode
is
   Max_Clock_Hz : constant := ATmega328P_HAL_Config.F_CPU / 2;

   --  Configuration: ATmega-specific (D8), same fields as ATmega328P.SPI's
   --  except that the clock is any divider of F_CPU / 2 (UBRR0 is 12 bits),
   --  given as an upper bound like Machine.SPI.Config.Clock_Hz.
   type Config is record
      Clock_Hz  : Interfaces.Unsigned_32 range 1 .. Max_Clock_Hz := 1_000_000;
      Mode      : Natural range 0 .. 3 := 0;      --  UCPOL0/UCPHA0
      MSB_First : Boolean := True;                --  UDORD0 = 0
   end record;

   --  Mode select = MSPIM and transmitter or receiver on. A volatile read
   --  of the hardware bits, no RAM mirror.
   function Is_Active return Boolean
     with Volatile_Function,
          Global => (Input => (ATmega328P_PAC.USART0.UCSR0B,
                               ATmega328P_PAC.USART0.UCSR0C));

   --  Selects MSPIM, the SPI mode and the bit order in one UCSR0C write
   --  (the settings share the register with the mode select).
   procedure Enable (Cfg : Config := (others => <>))
     with Pre    => Active = Off,                    --  Tier A (§8.6)
          Post   => Active = Master_SPI,
          Global => (Output => (ATmega328P_PAC.USART0.UCSR0B,
                                ATmega328P_PAC.USART0.UCSR0C,
                                ATmega328P_PAC.USART0.UBRR0L,
                                ATmega328P_PAC.USART0.UBRR0H),
                     In_Out => (ATmega328P_PAC.Port_D.DDRD, Active));

   --  Never-blocking full-duplex data phase (§6.2), the shape of
   --  Machine.SPI.Generic_Master. No Tier A precondition, for the reason
   --  given in ATmega328P.USART0.UART.
   function  Can_Push return Boolean
     with Inline_Always, Volatile_Function,
          Global => (Input => ATmega328P_PAC.USART0.UCSR0A);

   procedure Push (Data : Machine.Byte;
                   Status : in out Machine.SPI.Bus_Status)
     with Inline_Always,                  --  clear TXC0, UDR0 := Data
          Global => (In_Out => (ATmega328P_PAC.USART0.UCSR0A,
                                ATmega328P_PAC.USART0.UDR0)),
                     --  In_Out: a chained skip writes neither
          Post   => (if Status'Old /= Machine.SPI.Ok
                     then Status = Status'Old);    --  §7.1 rule 1

   function  Can_Pop return Boolean
     with Inline_Always, Volatile_Function,
          Global => (Input => ATmega328P_PAC.USART0.UCSR0A);

   procedure Pop (Data : out Machine.Byte;
                  Status : in out Machine.SPI.Bus_Status)
     with Inline_Always,                  --  reads UDR0
          Global => (In_Out => ATmega328P_PAC.USART0.UDR0),
          Post   => (if Status'Old /= Machine.SPI.Ok
                     then Status = Status'Old and Data = 0);
end ATmega328P.USART0.MSPIM;
