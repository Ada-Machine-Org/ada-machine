--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Spike 5: firmware of a radio-control receiver, the RX-F801.
--
--  Power up with channel 8 shorted to GND to bind: the LED is on until the
--  binding is stored. Then it tells every four seconds what was found: one
--  flash for D8, two for D16, three for D16 with more than 8 channels, four
--  for LR12. The third of D16 comes only when the transmitter has left its
--  bind mode, as binding does not tell. Remove the jumper and power up again.
--
--  In operation the LED is on while the transmitter is heard. When it has
--  been silent for a second, the failsafe sets in as it is set in the
--  transmitter: no pulses, the last ones, or fixed ones. Without such a
--  setting there are none; motor controllers take that as "off". There are
--  none before the first packet either, whatever is set.
--
--  A receiver that cannot work outputs nothing and blinks: two short flashes
--  a second if nothing is bound, ten if the radio chip does not answer. It
--  tries the chip again every second.
--
--  The watchdog restarts a receiver that has stopped working (Vital_Signs).
--  Until the next power-up, the LED then goes out for a moment every second
--  while the transmitter is heard. If it is not heard within a second after
--  that, the failsafe sets in.
with ATmega328P.Timer1;
with FrSky.Failsafe;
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

   type Mode is
     (Binding,
      Showing,         --  bound just now, channel 8 still at GND: receive, but
                       --  put out nothing, and flash what was found
      Flying);

   --  Groups of flashes, each 0.13 s long and 0.13 s apart, every 4.2 s.
   function In_Flash (T : ATmega328P.Timer1.Ticks) return Boolean is
     (T mod 2 ** 19 < 2 ** 18
      and then T mod 2 ** 23 / 2 ** 19 <
        (case Receiver.Speaks is
            when FrSky.Family_D8   => 1,
            when FrSky.Family_D16  =>
              (if Receiver.Hears_Sixteen then 3 else 2),
            when FrSky.Family_LR12 => 4));

   Bind      : Boolean;
   Restarted : Boolean;
   Answers   : Boolean;
   Now       : Mode;
   Stored    : Rx_Protocol.Full_Binding;
   Valid     : Boolean;
   Failsafe  : FrSky.Failsafe.Setting_Banks;
   What      : Receiver.Event;
   T         : ATmega328P.Timer1.Ticks;
begin
   Setup (Bind, Restarted);
   if Bind then
      Now := Binding;
      LED.Set (High);
      Receiver.Start_Binding;
   else
      Now := Flying;
      Store.Load (Stored, Valid);
      while not Valid loop
         --  A dead radio is the worse news, and binding would not cure it.
         Check_Radio (Answers);
         Blink (if Answers then Not_Bound else No_Radio);
      end loop;
      Settings.Load (Stored, Failsafe);
      Receiver.Start (Stored, Failsafe,
                      After => (if Restarted then Receiver.In_Flight
                                else Receiver.Switched_On));
   end if;

   loop
      Receiver.Poll (What);
      case What is
         when Receiver.None =>
            null;
         when Receiver.New_Channels =>
            if Now = Flying then
               Drive_Servos (Receiver.Current_Channels);
               T := ATmega328P.Timer1.Now;
               LED.Set (if Restarted and then In_Gap (T) then Low else High);
            end if;
            if Receiver.Shows_Voltage then
               Measure_Supply;
            end if;
            Settings.Step;
            Hang_Test.Values_Arrived;
         when Receiver.Signal_Lost =>
            if Now = Flying then
               Drive_Failsafe (Receiver.Current_Channels);
            end if;
            LED.Set (Low);
         when Receiver.New_Failsafe =>
            Settings.Keep
              (Receiver.Current_Binding, Receiver.Current_Failsafe);
         when Receiver.Bound =>
            --  The binding last: if the power fails in between, the old one
            --  is still there, without settings.
            Settings.Clear;
            Store.Save (Receiver.Current_Binding, Valid);
            if Valid then
               LED.Set (Low);
               Now := Showing;
               Receiver.Start (Receiver.Current_Binding);
            else
               Blink (Not_Bound);
               LED.Set (High);
               Receiver.Start_Binding;
            end if;
         when Receiver.Radio_Fault =>
            if Now = Flying then
               Drive_Failsafe (Receiver.Current_Channels);
            end if;
            Blink (No_Radio);
            if Now = Binding then
               LED.Set (High);
               Receiver.Start_Binding;
            else
               Receiver.Restart;
            end if;
      end case;
      if Now = Showing then
         T := ATmega328P.Timer1.Now;
         LED.Set (if In_Flash (T) then High else Low);
      end if;
      Keep_Alive;
   end loop;
end Main;
