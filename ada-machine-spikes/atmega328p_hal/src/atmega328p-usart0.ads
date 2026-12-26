--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  atmega328p-usart0.ads -- USART0, a peripheral with two interfaces
--  (README §6.1, §8.6): the asynchronous UART (child .UART) and master SPI
--  mode, MSPIM (child .MSPIM). This parent owns what the shifter shares:
--  Is_Idle and Disable. Each child owns Enable (Config), Is_Active and its
--  own data phase.
--
--  Tier A exclusion (§8.6): which interface is enabled is tracked by the
--  ghost Active -- a proof model only, removed from the binary. The
--  hardware's mode-select and enable bits are the real state; Is_Active
--  in each child reads them. A ghost is needed because Is_Active, being a
--  volatile read, may not appear in a SPARK contract.
with ATmega328P_PAC.USART0;

package ATmega328P.USART0
  with Preelaborate, SPARK_Mode
is
   type Interface_Kind is (Off, Async_UART, Master_SPI);

   --  Power-on reset: USART0 disabled. Starts Off; see Disable and the
   --  children's Enable for how it moves.
   Active : Interface_Kind := Off with Ghost;

   --  Nothing left to shift out: the transmitter is disabled, or UDR0 is
   --  empty and the last frame has left the shift register (TXC0). The
   --  data phases clear TXC0 when they start a frame, so it means "since
   --  the last frame". Caveat: TXC0 is only ever set by a completed frame,
   --  so after Enable and before the first frame this reads False.
   function Is_Idle return Boolean
     with Volatile_Function,
          Global => (Input => (ATmega328P_PAC.USART0.UCSR0A,
                               ATmega328P_PAC.USART0.UCSR0B));

   --  Statusless teardown (§7.1 rule 7): turns off receiver and
   --  transmitter at once. Aborts a frame in flight -- waiting for Is_Idle
   --  first is the caller's (L3's) job, since L2 never waits.
   procedure Disable
     with Global => (Output => (ATmega328P_PAC.USART0.UCSR0B, Active)),
          Post   => Active = Off;
end ATmega328P.USART0;
