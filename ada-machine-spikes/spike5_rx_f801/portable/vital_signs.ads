--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Vital_Signs -- does the receiver still do its work? The main loop asks,
--  and serves the watchdog only if so. That the loop comes round at all shows
--  that nothing in it hangs. The rest is asked here:
--
--    * the clock's interrupt has come: without it, time stands still for the
--      receiver, and it would not notice a lost transmitter;
--    * the pulse interrupt has come, if pulses are wanted;
--    * while a transmitter's values are being output, they are not much older
--      than the receiver allows. The failsafe should have set in long before.
--
--  Clock_Beat and Pulse_Beat belong to the interrupts, the others to the main
--  program. Nobody has to hold interrupts off: a beat that comes while
--  Examine runs may be missed, and the next one counts.
package Vital_Signs
  with SPARK_Mode,
       Abstract_State =>
         ((Beats with External => (Async_Readers, Async_Writers)),
          Watch),
       Initializes => (Beats, Watch)
is
   procedure Clock_Beat with Global => (In_Out => Beats);
   procedure Pulse_Beat with Global => (In_Out => Beats);

   procedure Expect_Pulse_Beats with Global => (In_Out => Watch);

   --  What is being output from now on: values that others have to follow, or
   --  what the failsafe asks for, which may stay for ever, or nothing.
   procedure Values_Set      with Global => (In_Out => Watch);
   procedure Values_May_Stay with Global => (In_Out => Watch);

   --  How old values may get, in beats of the clock: 1.3 s, with one beat
   --  every 32.8 ms. The receiver's own limit is 1 s.
   Oldest : constant := 40;

   --  True at most once for each beat of the clock.
   procedure Examine (Alive : out Boolean)
     with Global => (In_Out => (Beats, Watch));
end Vital_Signs;
