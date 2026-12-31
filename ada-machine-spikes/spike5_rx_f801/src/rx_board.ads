--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Rx_Board -- the RX-F801 as this firmware sees it: the receiver on its
--  radio chip, eight servo outputs, an LED and the bind jumper.
with ATmega328P.Generic_Pin, ATmega328P.Timer1, ATmega328P.Delays;
with ATmega328P.EEPROM, ATmega328P.Watchdog;
with Machine.Blocking.Bitbang_SPI, Machine.Blocking.Generic_Delays;
with Machine.GPIO.Generic_Digital_Out, Machine.GPIO.Generic_Digital_In;
with Machine.NVM.Generic_Byte_Memory;
with Machine.SPI.Generic_Chip_Select;
with Binding_Store, Failsafe_Store;
with CC2500, FrSky.Receiver;
with Rx_Protocol;
with Rx_Wiring; use Rx_Wiring;

package Rx_Board
  with SPARK_Mode
is

   --  Radio
   package SCK_Pin  is new ATmega328P.Generic_Pin (Radio_SCK_Pin);
   package MOSI_Pin is new ATmega328P.Generic_Pin (Radio_MOSI_Pin);
   package MISO_Pin is new ATmega328P.Generic_Pin (Radio_MISO_Pin);
   package CS_Pin   is new ATmega328P.Generic_Pin (Radio_CS_Pin);
   package GDO0_Pin is new ATmega328P.Generic_Pin (Radio_GDO0_Pin);

   package SCK  is new Machine.GPIO.Generic_Digital_Out (SCK_Pin.Set);
   package MOSI is new Machine.GPIO.Generic_Digital_Out (MOSI_Pin.Set);
   package MISO is new Machine.GPIO.Generic_Digital_In  (MISO_Pin.Get);
   package CS_Out is new Machine.GPIO.Generic_Digital_Out (CS_Pin.Set);
   package GDO0 is new Machine.GPIO.Generic_Digital_In  (GDO0_Pin.Get);

   package SPI is new Machine.Blocking.Bitbang_SPI (SCK, MOSI, MISO);
   package CS  is new Machine.SPI.Generic_Chip_Select
     (CS_Out, Machine.SPI.Active_Low);
   package Wait is new Machine.Blocking.Generic_Delays
     (Delay_Us => ATmega328P.Delays.Delay_Us,
      Delay_Ms => ATmega328P.Delays.Delay_Ms);
   package Radio is new CC2500 (SPI.As_Blocking, CS, Wait);

   package Receiver is new FrSky.Receiver
     (Protocol     => Rx_Protocol,
      Radio        => Radio,
      GDO0         => GDO0,
      Ticks        => ATmega328P.Timer1.Ticks,
      Ticks_Per_Ms => ATmega328P.Timer1.Ticks_Per_Ms,
      Now          => ATmega328P.Timer1.Now);

   package LED is new ATmega328P.Generic_Pin (LED_Pin);

   --  Watchdog, pins, clock and interrupts; no pulses yet. Call it first.
   --
   --  Bind tells whether the board was switched on with channel 8 shorted to
   --  GND. Channel 8 then stays an input: driving it high would be a short
   --  circuit. After any other reset Bind is False, whatever channel 8 reads:
   --  that may be in flight, and binding would be the end of it.
   --  Restarted: by the watchdog.
   procedure Setup (Bind, Restarted : out Boolean);

   --  To be called in every round of the main loop: serves the watchdog, if
   --  Vital_Signs has no objection. Time_Out is nominal. The longest time
   --  without a call is that of Receiver.Start, about 60 ms; a beat of the
   --  clock can add 33 ms.
   Time_Out : constant ATmega328P.Watchdog.Time_Out :=
     ATmega328P.Watchdog.T_250_Ms;
   procedure Keep_Alive;

   --  Wait, and keep alive.
   procedure Pause (Ms : Machine.Milliseconds);

   --  Reset the radio chip and see whether it is there. Start and
   --  Start_Binding of the Receiver do this too.
   procedure Check_Radio (Answers : out Boolean);

   --  Take the last measurement of the supply voltage, if there is one, for
   --  the telemetry, and start the next. Does not wait. Of use only if
   --  Receiver.Shows_Voltage.
   procedure Measure_Supply;

   --  Output these values, one pulse per channel every 20 ms, until told
   --  otherwise, but none for a channel without a value. Those of the
   --  transmitter must be followed by new ones, or the watchdog restarts the
   --  receiver; those of the failsafe may stay.
   procedure Drive_Servos (Values : FrSky.Channels);
   procedure Drive_Failsafe (Values : FrSky.Channels);

   package Memory is new Machine.NVM.Generic_Byte_Memory
     (Address     => ATmega328P.EEPROM.Address,
      Is_Ready    => ATmega328P.EEPROM.Is_Ready,
      Read        => ATmega328P.EEPROM.Read,
      Start_Write => ATmega328P.EEPROM.Start_Write);
   package Store is new Binding_Store
     (Rx_Protocol, Memory, While_Saving => Keep_Alive);
   package Settings is new Failsafe_Store
     (Rx_Protocol, Memory, While_Saving => Keep_Alive);

private
   procedure Timer1_Overflow
     with Export, External_Name => "__vector_13";
   pragma Machine_Attribute (Timer1_Overflow, "signal");
   procedure Pulse_Edge
     with Export, External_Name => "__vector_11";      --  compare A
   pragma Machine_Attribute (Pulse_Edge, "signal");
end Rx_Board;
