--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
with ESP8266.GPIO;

package body ISP_Board
  with SPARK_Mode
is
   use Machine.GPIO;

   Half_Period : Machine.Microseconds := 150;

   procedure Set_Half_Clock (Us : Machine.Microseconds) is
   begin
      Half_Period := Us;
   end Set_Half_Clock;

   procedure Half_Clock is
   begin
      Delays.Delay_Us (Half_Period);
   end Half_Clock;

   --  The pull-ups of the ESP8266, some 50 kOhm to 3.3 V, are on during a
   --  session only. With them, the answer is the same every time if nothing is
   --  connected.
   procedure Set_Reset (To : Level) is
   begin
      case To is
         when Low  => Reset.Configure_Open_Drain (Low, ESP8266.GPIO.Pull_Up);
         when High => Reset.Set (High);
      end case;
   end Set_Reset;

   procedure Take_Lines is
   begin
      SCK.Configure_Output (Low);
      MOSI.Configure_Output (Low);
      MISO.Configure_Input (ESP8266.GPIO.Pull_Up);
   end Take_Lines;

   procedure Release_Lines is
   begin
      --  RESET first, while SCK rests. Not Configure_Input: on its way there
      --  the pin would be an ordinary output for a moment, and high.
      Reset.Configure_Open_Drain (High);
      SCK.Configure_Input;
      MOSI.Configure_Input;
      MISO.Configure_Input;
   end Release_Lines;

   procedure Setup is
   begin
      Release_Lines;
      ESP8266.Clock.Enable;
      ESP8266.UART0.Enable;
      LED.Configure_Output (High);                          --  off
   end Setup;

   procedure Set_LED (On : Boolean) is
   begin
      LED.Set (if On then Low else High);
   end Set_LED;

end ISP_Board;
