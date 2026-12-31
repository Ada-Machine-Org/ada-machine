--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  FrSky.Receiver -- the receiver's state machine over a CC2500: bind,
--  find the transmitter, hop with it, answer with telemetry, notice when it
--  is gone. Poll never waits for the radio; call it at least every 100 us
--  or so, because its call is what timestamps a packet. Only Start and
--  Start_Binding take long (47 ms, 1 ms), for calibration; and Poll itself,
--  every Renew_After seconds that it searches in vain: it then sets up the
--  radio anew, which may have lost its settings, for example by a dip of the
--  supply that the processor survived.
--
--  All channels that arrive are kept, also those that no servo output is for:
--  see Current_Reception.
--
--  Time comes in through three formals instead of Machine.Generic_Clock:
--  that contract's "Ticks_Per_Second : Positive" cannot express the 2 MHz
--  needed here where Integer has 16 bits, as on AVR (TODO.md #16).
--
--  In SPARK. GNATprove looks at a generic through its instances: the one in
--  spike 5 (Rx_Board), for each protocol. host_test runs this unit against a
--  simulated chip.
with CC2500;
with FrSky.Generic_Protocol;
with Machine.GPIO.Generic_Digital_In;
generic
   with package Protocol is new FrSky.Generic_Protocol (<>);
   with package Radio is new CC2500 (<>);
   with package GDO0 is new Machine.GPIO.Generic_Digital_In (<>);
   --  High while a packet waits to be read
   type Ticks is mod <>;             --  at least 32 bits
   Ticks_Per_Ms : Positive;          --  at least 100: 10 us
   with function Now return Ticks;
package FrSky.Receiver
  with SPARK_Mode
is

   type Event is
     (None,
      New_Channels,     --  Current_Channels has fresh values
      Signal_Lost,      --  none came for Hold_Ms: act on it (failsafe)
      Bound,            --  Current_Binding is complete; store it
      Radio_Fault);     --  the chip does not answer; Radio_Status says more

   Hold_Ms     : constant := 1_000;
   Renew_After : constant := 10;       --  seconds

   --  Both reset the radio first. Start listens for the transmitter of B.
   --  Start_Binding listens for any that is binding, and finds out the
   --  frequency offset between the two crystals on the way.
   procedure Start (B : Protocol.Full_Binding);
   procedure Start_Binding;

   procedure Poll (What : out Event);

   --  For the servo outputs: the bank that the transmitter's model has set
   --  for this receiver. A channel without a value gets no pulse.
   function Current_Channels return Channels;
   --  Everything, for a serial output. Not an event: ask when a frame is due.
   function Current_Reception return Reception;
   function Hears_Sixteen return Boolean;     --  Current_Reception.Sixteen
   function Current_Binding  return Protocol.Full_Binding;
   function Is_Locked        return Boolean;
   function RSSI             return RSSI_dBm;
   function Radio_Status     return Radio.Device_Status;
   function Speaks           return Family;
   function Shows_Voltage    return Boolean;  --  the transmitter shows A1 so

   --  Sent as A1 and A2 with the telemetry from now on.
   procedure Set_Analogue (A1, A2 : Analogue_Value);

end FrSky.Receiver;
