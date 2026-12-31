--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  FrSky.Failsafe -- what the channels are to do when the transmitter is no
--  longer heard. Its user chooses that, and it sends the choice from time to
--  time while it is in operation, a little in each of several packets.
--
--  Which part of a packet is such a setting is the protocol's business (for
--  D16: FrSky.D16.Take_Failsafe). Here is what counts as a complete set, and
--  what comes of one. FrSky.Receiver has the clock and puts it together.
package FrSky.Failsafe
  with Pure, SPARK_Mode
is
   --  For one channel: no pulses, the last value there was, or a fixed one.
   No_Pulses : constant Pulse := No_Value;
   Hold_Last : constant Pulse := 1;                 --  no width of a pulse
   subtype Setting is Pulse
     with Static_Predicate => Setting in No_Pulses | Hold_Last | Servo_Pulse;
   type Settings is array (Channel) of Setting;
   --  Also what a receiver does as long as it has not been told anything.
   All_Off : constant Settings := (others => No_Pulses);
   type Setting_Banks is array (Bank) of Settings;

   --  What to put out for a channel from now on. Heard: the transmitter has
   --  been, since the receiver started. A channel for which it has never sent
   --  a value does not come to life by its loss.
   function Output (S : Setting; Last : Channel_Value; Heard : Boolean)
     return Channel_Value is
     (case S is
         when No_Pulses   => No_Value,
         when Hold_Last   => Last,
         when Servo_Pulse =>
           (if Heard and then Last = No_Value then No_Value else S));

   --  ---- Complete or not ----

   --  The transmitter sends all settings in packets that follow each other,
   --  16 at most, and does so again some 9 s later. If one of them is lost,
   --  the rest could be completed from the next time. But nothing in the
   --  packets says that they belong together. If the user has changed the
   --  settings in between, that would be a mixture of the old and the new
   --  ones: for example the throttle's of before. So only what arrived within
   --  Burst_Ms counts as a set, and the set before stays in use until then.
   Burst_Ms : constant := 500;

   --  A transmitter without a setting sends nothing, and cannot say that it
   --  has none any more. That shows after a while: when so many packets have
   --  come, 72 s at 9 ms each, without a setting among them. The settings are
   --  then forgotten. A transmitter that has some has sent them seven times.
   Forget_After : constant := 8_000;
   type Packet_Count is range 0 .. Forget_After with Size => 16;

   type Channel_Set is array (Channel) of Boolean;
   type Collection is record
      Have    : Channel_Set := (others => False);
      Told    : Settings    := All_Off;
      Spoiled : Boolean     := False;       --  one channel, two settings
   end record;
   Empty : constant Collection := (others => <>);
   type Collections is array (Bank) of Collection;

   procedure Add (To : in out Collection; C : Channel; S : Setting)
     with Post => (for all D in Channel =>
                     (if D = C then To.Have (D) and then To.Told (D) = S
                      else To.Have (D) = To.Have'Old (D)
                        and then To.Told (D) = To.Told'Old (D)));

   --  Every channel that the transmitter sends, going by the values Live, has
   --  its setting. The others have none to get: a transmitter can be set to
   --  12 channels. They stay off.
   function Is_Complete (From : Collection; Live : Channels) return Boolean is
     (not From.Spoiled
      and then (for some C in Channel => Live (C) /= No_Value)
      and then (for all C in Channel =>
                  From.Have (C) or else Live (C) = No_Value));
end FrSky.Failsafe;
