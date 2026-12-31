--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  ISP_Board -- the devkit as this program sees it: four lines to an
--  ATmega328P, a serial port to the computer, and an LED.
with ESP8266.Clock, ESP8266.UART0, ESP8266.Generic_Pin;
with Machine.Generic_Clock, Machine.UART.Generic_Port;
with Machine.GPIO.Generic_Digital_Out, Machine.GPIO.Generic_Digital_In;
with Machine.Blocking.Delays, Machine.Blocking.Bitbang_SPI;
with AVR_ISP.Target, AVR_ISP.STK500;
with ISP_Wiring; use ISP_Wiring;

package ISP_Board
  with SPARK_Mode
is
   package Clock_Sig is new Machine.Generic_Clock
     (Ticks            => ESP8266.Clock.Ticks,
      Ticks_Per_Second => ESP8266.Clock.Ticks_Per_Second,
      Now              => ESP8266.Clock.Now);
   package Delays is new Machine.Blocking.Delays (Clock_Sig);

   package UART0_Sig is new Machine.UART.Generic_Port
     (Frame       => ESP8266.UART0.Frame,
      Is_Tx_Ready => ESP8266.UART0.Is_Tx_Ready,
      Put_Frame   => ESP8266.UART0.Put_Frame,
      Is_Rx_Ready => ESP8266.UART0.Is_Rx_Ready,
      Get_Frame   => ESP8266.UART0.Get_Frame);

   package MOSI  is new ESP8266.Generic_Pin (MOSI_Pin);
   package MISO  is new ESP8266.Generic_Pin (MISO_Pin);
   package SCK   is new ESP8266.Generic_Pin (SCK_Pin);
   package Reset is new ESP8266.Generic_Pin (Reset_Pin);
   package LED   is new ESP8266.Generic_Pin (LED_Pin);

   package MOSI_Out is new Machine.GPIO.Generic_Digital_Out (MOSI.Set);
   package MISO_In  is new Machine.GPIO.Generic_Digital_In (MISO.Get);
   package SCK_Out  is new Machine.GPIO.Generic_Digital_Out (SCK.Set);

   procedure Set_Half_Clock (Us : Machine.Microseconds);
   procedure Half_Clock;
   package SPI is new Machine.Blocking.Bitbang_SPI
     (SCK_Out, MOSI_Out, MISO_In, Half_Clock);

   --  High lets go of the line. The pin is open drain from Setup on, also
   --  outside of a session, so it cannot drive the line high.
   procedure Set_Reset (To : Machine.GPIO.Level);
   package Reset_Out is new Machine.GPIO.Generic_Digital_Out (Set_Reset);
   package Reset_In  is new Machine.GPIO.Generic_Digital_In (Reset.Get);

   procedure Take_Lines;
   --  Also what a crash does, see spike7_avr_isp_board. Uses no variables.
   procedure Release_Lines;

   package Chip is new AVR_ISP.Target
     (SPI            => SPI.As_Blocking,
      Wait           => Delays.As_Signature,
      Set_Half_Clock => Set_Half_Clock,
      Reset_Out      => Reset_Out,
      Reset_In       => Reset_In,
      Take_Lines     => Take_Lines,
      Release_Lines  => Release_Lines);
   package Server is new AVR_ISP.STK500 (Chip, UART0_Sig, Clock_Sig);

   --  Lets go of the four lines first, then clock, serial port, LED.
   procedure Setup;
   procedure Set_LED (On : Boolean);
end ISP_Board;
