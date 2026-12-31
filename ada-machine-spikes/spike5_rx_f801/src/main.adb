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
--  a second if nothing is bound, ten if the radio chip does not answer.
with ATmega328P.Delays;
with Machine.GPIO; use Machine.GPIO;
with Rx_Board; use Rx_Board;
with Rx_Protocol;

procedure Main
  with SPARK_Mode, No_Return
is
   use type Receiver.Event;

   type Fault is (Not_Bound, No_Radio);

   procedure Blink_Forever (Why : Fault)
     with No_Return;

   procedure Blink_Forever (Why : Fault) is
      On  : constant Machine.Milliseconds :=
        (case Why is when Not_Bound => 100, when No_Radio => 50);
      Off : constant Machine.Milliseconds :=
        (case Why is when Not_Bound => 400, when No_Radio => 50);
   begin
      Stop_Servos;
      loop
         LED.Set (High);
         ATmega328P.Delays.Delay_Ms (On);
         LED.Set (Low);
         ATmega328P.Delays.Delay_Ms (Off);
      end loop;
   end Blink_Forever;

   Bind_Jumper : Boolean;
   Answers     : Boolean;
   Binding     : Rx_Protocol.Full_Binding;
   Valid       : Boolean;
   What        : Receiver.Event;
begin
   Setup (Bind_Jumper);
   if Bind_Jumper then
      LED.Set (High);
      Receiver.Start_Binding;
   else
      Store.Load (Binding, Valid);
      if not Valid then
         --  A dead radio is the worse news, and binding would not cure it.
         Check_Radio (Answers);
         Blink_Forever (if Answers then Not_Bound else No_Radio);
      end if;
      Receiver.Start (Binding);
   end if;

   loop
      Receiver.Poll (What);
      case What is
         when Receiver.None =>
            null;
         when Receiver.New_Channels =>
            Drive_Servos (Receiver.Current_Channels);
            LED.Set (High);
            if Rx_Protocol.Shows_Voltage then
               Measure_Supply;
            end if;
         when Receiver.Signal_Lost =>
            Stop_Servos;
            LED.Set (Low);
         when Receiver.Bound =>
            Store.Save (Receiver.Current_Binding);
            LED.Set (Low);
         when Receiver.Radio_Fault =>
            Blink_Forever (No_Radio);
      end case;
   end loop;
end Main;
