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
--  When the transmitter is lost, the values become what its user has set as
--  failsafe there (FrSky.Failsafe). The caller goes on to put out what
--  Current_Channels says, and only stores the settings.
--
--  Time comes in through three formals instead of Machine.Generic_Clock:
--  that contract's "Ticks_Per_Second : Positive" cannot express the 2 MHz
--  needed here where Integer has 16 bits, as on AVR (TODO.md #16).
--
--  In SPARK. GNATprove looks at a generic through its instances: the one in
--  spike 5 (Rx_Board), for each protocol. host_test runs this unit against a
--  simulated chip.
with CC2500;
with FrSky.Failsafe;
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
      Signal_Lost,      --  none came for Hold_Ms: Current_Channels is what
                        --  the failsafe asks for
      New_Failsafe,     --  Current_Failsafe has changed; store it
      Bound,            --  Current_Binding is complete; store it
      Radio_Fault);     --  the chip does not answer; Radio_Status says more.
                        --  Current_Channels as for Signal_Lost

   Hold_Ms     : constant := 1_000;
   Renew_After : constant := 10;       --  seconds

   --  All three reset the radio first. Start listens for the transmitter of B;
   --  Settings are its settings for the failsafe, as last heard. Restart goes
   --  on after a Radio_Fault: the values stay as they are. Start_Binding
   --  listens for any transmitter that is binding, and finds out the
   --  frequency offset between the two crystals on the way.
   --
   --  Before the first packet, no channel has a value: the transmitter is
   --  often switched on last, and a failsafe that runs a motor would run it on
   --  the bench. Only In_Flight, the transmitter counts as lost now, and the
   --  failsafe sets in after Hold_Ms.
   type Occasion is (Switched_On, In_Flight);
   procedure Start (B        : Protocol.Full_Binding;
                    Settings : Failsafe.Setting_Banks :=
                      (others => Failsafe.All_Off);
                    After    : Occasion := Switched_On);
   procedure Restart;
   procedure Start_Binding;

   procedure Poll (What : out Event);

   --  For the servo outputs: the bank that the transmitter's model has set
   --  for this receiver. A channel without a value gets no pulse.
   function Current_Channels return Channels;
   --  Everything, for a serial output. Not an event: ask when a frame is due.
   function Current_Reception return Reception;
   function Hears_Sixteen return Boolean;     --  Current_Reception.Sixteen
   function Current_Binding  return Protocol.Full_Binding;
   function Current_Failsafe return Failsafe.Setting_Banks;
   function Is_Locked        return Boolean;
   function RSSI             return RSSI_dBm;
   function Radio_Status     return Radio.Device_Status;
   function Speaks           return Family;
   function Shows_Voltage    return Boolean;  --  the transmitter shows A1 so

   --  Sent as A1 and A2 with the telemetry from now on.
   procedure Set_Analogue (A1, A2 : Analogue_Value);

end FrSky.Receiver;
