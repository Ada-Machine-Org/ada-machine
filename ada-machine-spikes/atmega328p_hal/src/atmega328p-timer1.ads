--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  ATmega328P.Timer1 -- a clock with a resolution of half a microsecond (at
--  16 MHz) and a compare interrupt on the same time base, for spike 5: the
--  clock times the radio, the compare interrupt the servo pulses.
--  ATmega328P.Clock (Timer0, 1 ms) is too coarse for either.
--
--  The rate is given per millisecond: per second it does not fit Integer,
--  which has 16 bits here, and so not Machine.Generic_Clock (TODO.md #16).
--
--  The application attaches the two handlers (D5): On_Overflow to
--  __vector_13; for compare A, __vector_11, its own, which calls
--  Advance_Compare.
with Interfaces;
with ATmega328P.Critical_Section;
with ATmega328P_HAL_Config;
with ATmega328P_PAC.Timer1;

package ATmega328P.Timer1
  with SPARK_Mode,
       Abstract_State => (State with External => (Async_Readers,
                                                  Async_Writers)),
       Initializes    => State
is
   package Regs renames ATmega328P_PAC.Timer1;

   pragma Compile_Time_Error
     (ATmega328P_HAL_Config.F_CPU mod 8_000 /= 0,
      "F_CPU must be a multiple of 8 kHz for a whole number of ticks per ms");

   type Ticks is mod 2 ** 32;                 --  wraps after 35 min at 16 MHz
   Ticks_Per_Ms : constant := ATmega328P_HAL_Config.F_CPU / 8 / 1_000;

   --  Start counting. The compare interrupt stays off.
   procedure Enable
     with Global => (Output => (State, Regs.TCCR1A, Regs.TCCR1B, Regs.TCNT1H,
                                Regs.TCNT1L, Regs.TIFR1, Regs.TIMSK1));

   --  Inline_Always, as in ATmega328P.Clock: it holds off interrupts with
   --  AVR instructions, which the host build must not see.
   function Now return Ticks
     with Inline_Always, Volatile_Function,
          Global => (Input => (State, Regs.TCNT1L, Regs.TCNT1H, Regs.TIFR1));
   procedure On_Overflow
     with Global => (In_Out => State);

   --  First compare match After ticks from now, and enable its interrupt.
   procedure Start_Compare (After : Interfaces.Unsigned_16)
     with Inline_Always,
          Global => (Input  => (Regs.TCNT1L, Regs.TCNT1H),
                     Output => (Regs.OCR1AH, Regs.OCR1AL, Regs.TIFR1,
                                Regs.TIMSK1, Critical_Section.State),
                     In_Out => State);
   --  From the handler: the next match By ticks after the last one, however
   --  late the handler ran. By must be longer than the handler takes.
   procedure Advance_Compare (By : Interfaces.Unsigned_16)
     with Global => (Output => (Regs.OCR1AH, Regs.OCR1AL), In_Out => State);
end ATmega328P.Timer1;
