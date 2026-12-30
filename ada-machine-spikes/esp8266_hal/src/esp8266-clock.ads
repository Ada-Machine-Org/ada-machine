--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  ESP8266.Clock -- time from the timer FRC2 (§6.5), 0.2 us per tick.
--
--  FRC2 and not the processor's cycle counter CCOUNT: that one belongs to a
--  tasking runtime, and runs at 80 or 160 MHz depending on the runtime's
--  settings. FRC2 always has the 80 MHz of the bus. The runtimes of Ada
--  Machine leave it alone; the SDK of Espressif does not.
--
--  The counter wraps around after 859 s: compute with differences.
--  For delays, instantiate Machine.Blocking.Delays with this clock.
with ESP8266_PAC.Timer;

package ESP8266.Clock
  with Preelaborate, SPARK_Mode
is
   type Ticks is mod 2**32;
   Ticks_Per_Second : constant := 80_000_000 / 16;

   --  Start the timer. Before that, Now stands still, and a delay never
   --  ends.
   procedure Enable
     with Global => (Output => (ESP8266_PAC.Timer.FRC2_LOAD,
                                ESP8266_PAC.Timer.FRC2_CTRL));

   function Now return Ticks
     with Inline_Always, Volatile_Function,
          Global => (Input => ESP8266_PAC.Timer.FRC2_COUNT);
end ESP8266.Clock;
