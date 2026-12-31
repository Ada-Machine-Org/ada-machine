--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Spike 5: firmware of a radio-control receiver, the RX-F801.
--
--  Power up with channel 8 shorted to GND to bind: the LED is on, and goes
--  off when the binding is stored. Remove the jumper and power up again.
--
--  In operation the LED is on while the transmitter is heard. When it has
--  been silent for a second the servo pulses stop (failsafe); motor
--  controllers take that as "off". There are none before the first packet
--  either.
--
--  A receiver that cannot work outputs nothing and blinks: two short flashes
--  a second if nothing is bound, ten if the radio chip does not answer. It
--  tries the chip again every second.
--
--  The watchdog restarts a receiver that has stopped working (Vital_Signs).
--  Until the next power-up, the LED then goes out for a moment every second
--  while the transmitter is heard.
with ATmega328P.Timer1;
with Hang_Test;
with Machine.GPIO; use Machine.GPIO;
with Rx_Board; use Rx_Board;
with Rx_Protocol;

procedure Main
  with SPARK_Mode, No_Return
is
   use type Receiver.Event, ATmega328P.Timer1.Ticks;

   type Fault is (Not_Bound, No_Radio);

   --  For a second.
   procedure Blink (Why : Fault) is
      On  : constant Machine.Milliseconds :=
        (case Why is when Not_Bound => 100, when No_Radio => 50);
      Off : constant Machine.Milliseconds :=
        (case Why is when Not_Bound => 400, when No_Radio => 50);
      type Flash is range 1 .. 10;
      Last : constant Flash :=
        (case Why is when Not_Bound => 2, when No_Radio => 10);
   begin
      for F in 1 .. Last loop
         LED.Set (High);
         Pause (On);
         LED.Set (Low);
         Pause (Off);
      end loop;
   end Blink;

   --  Out for 0.13 s in every 1.05 s.
   function In_Gap (T : ATmega328P.Timer1.Ticks) return Boolean is
     (T mod 2 ** 21 < 2 ** 18);

   Bind      : Boolean;
   Restarted : Boolean;
   Answers   : Boolean;
   Binding   : Rx_Protocol.Full_Binding;
   Valid     : Boolean;
   What      : Receiver.Event;
   T         : ATmega328P.Timer1.Ticks;
begin
   Setup (Bind, Restarted);
   if Bind then
      LED.Set (High);
      Receiver.Start_Binding;
   else
      Store.Load (Binding, Valid);
      while not Valid loop
         --  A dead radio is the worse news, and binding would not cure it.
         Check_Radio (Answers);
         Blink (if Answers then Not_Bound else No_Radio);
      end loop;
      Receiver.Start (Binding);
   end if;

   loop
      Receiver.Poll (What);
      case What is
         when Receiver.None =>
            null;
         when Receiver.New_Channels =>
            Drive_Servos (Receiver.Current_Channels);
            T := ATmega328P.Timer1.Now;
            LED.Set (if Restarted and then In_Gap (T) then Low else High);
            if Rx_Protocol.Shows_Voltage then
               Measure_Supply;
            end if;
            Hang_Test.Values_Arrived;
         when Receiver.Signal_Lost =>
            Stop_Servos;
            LED.Set (Low);
         when Receiver.Bound =>
            Store.Save (Receiver.Current_Binding);
            LED.Set (Low);
         when Receiver.Radio_Fault =>
            Stop_Servos;
            Blink (No_Radio);
            if Bind then
               LED.Set (High);
               Receiver.Start_Binding;
            else
               Receiver.Start (Receiver.Current_Binding);
            end if;
      end case;
      Keep_Alive;
   end loop;
end Main;
