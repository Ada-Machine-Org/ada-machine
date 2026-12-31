--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Pulse_Train -- servo pulses for all channels from one timer: they follow
--  one another, channel by channel, once per frame. A compare interrupt
--  calls Step at every edge; Step moves the pins and says how long to wait
--  for the next one.
--
--  Set and Stop belong to the main program, Step to the interrupt. Step may
--  interrupt them anywhere, so nobody has to hold interrupts off, which
--  would move an edge. The main program must not interrupt Step.
--  Either takes effect with the next frame, so a pulse is never cut short.
generic
   type Channel is range <>;
   type Ticks is mod <>;               --  the timer's own width
   Frame   : Ticks;
   Longest : Ticks;                    --  that a pulse can be
   with procedure Drive (C : Channel; High : Boolean);
package Pulse_Train
  with SPARK_Mode,
       Abstract_State =>
         ((Orders with External => (Async_Readers, Async_Writers)),
                                       --  from the main program to Step
          Progress),                   --  Step's own
       Initializes => (Orders, Progress)
is
   pragma Compile_Time_Error
     (Ticks'Pos (Longest) * (Channel'Pos (Channel'Last) -
                             Channel'Pos (Channel'First) + 1)
        >= Ticks'Pos (Frame),
      "the longest pulses of all channels do not fit into a frame");
   pragma Compile_Time_Error
     (Ticks'Pos (Longest) < 8, "there is no time left for a skipped channel");

   --  A channel with the width 0 gets no pulse. Its turn is a short time in
   --  which nothing happens, so that there are always as many calls of Step.
   subtype Width is Ticks range 0 .. Longest;
   type Widths is array (Channel) of Width;

   procedure Set (W : Widths)          --  and run
     with Global => (In_Out => Orders);
   procedure Stop                      --  no pulses: all pins stay low
     with Global => (In_Out => Orders);
   procedure Step (Wait : out Ticks);
end Pulse_Train;
