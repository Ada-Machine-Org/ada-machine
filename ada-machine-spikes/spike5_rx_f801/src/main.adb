--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Spike 5: firmware of a radio-control receiver, the RX-F801.
--
--  Power up with channel 8 shorted to GND to bind: the LED is on, and goes
--  off when the binding is stored. Remove the jumper and power up again.
--
--  In operation the LED is on while the transmitter is heard. When it has
--  been silent for a second the servo pulses stop (failsafe); motor
--  controllers take that as "off". There are none before the first packet
--  either. A receiver without a binding, or whose radio does not answer,
--  blinks and outputs nothing.
with ATmega328P.Delays;
with Binding_Store;
with FrSky_D8;
with Machine.GPIO; use Machine.GPIO;
with Rx_Board; use Rx_Board;

procedure Main
  with SPARK_Mode, No_Return
is
   use type Receiver.Event;

   procedure Blink_Forever
     with No_Return;

   procedure Blink_Forever is
   begin
      Stop_Servos;
      loop
         LED.Set (High);
         ATmega328P.Delays.Delay_Ms (100);
         LED.Set (Low);
         ATmega328P.Delays.Delay_Ms (400);
      end loop;
   end Blink_Forever;

   Bind_Jumper : Boolean;
   Binding     : FrSky_D8.Binding;
   Valid       : Boolean;
   What        : Receiver.Event;
begin
   Setup (Bind_Jumper);
   if Bind_Jumper then
      LED.Set (High);
      Receiver.Start_Binding;
   else
      Binding_Store.Load (Binding, Valid);
      if not Valid then
         Blink_Forever;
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
         when Receiver.Signal_Lost =>
            Stop_Servos;
            LED.Set (Low);
         when Receiver.Bound =>
            Binding_Store.Save (Receiver.Current_Binding);
            LED.Set (Low);
         when Receiver.Radio_Fault =>
            Blink_Forever;
      end case;
   end loop;
end Main;
