--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  ISP_Wiring -- which pin of the ESP8266 devkit goes where. This file is the
--  only one that says so.
with ESP8266; use ESP8266;
package ISP_Wiring
  with Pure, SPARK_Mode
is
   --  To the ATmega328P, all with 3.3 V. None of these four selects the
   --  ESP8266's boot mode, and none is driven before the program starts.
   MOSI_Pin  : constant Pin_Id := GPIO13;      --  PB3
   MISO_Pin  : constant Pin_Id := GPIO12;      --  PB4
   SCK_Pin   : constant Pin_Id := GPIO14;      --  PB5
   Reset_Pin : constant Pin_Id := GPIO5;       --  open drain, always

   LED_Pin   : constant Pin_Id := GPIO2;       --  on when Low

   --  UART0, to the USB converter of the devkit
   TX_Pin : constant Pin_Id := GPIO1;
   RX_Pin : constant Pin_Id := GPIO3;

   pragma Compile_Time_Error
     (MOSI_Pin in MISO_Pin | SCK_Pin | Reset_Pin | LED_Pin | TX_Pin | RX_Pin
      or else MISO_Pin in SCK_Pin | Reset_Pin | LED_Pin | TX_Pin | RX_Pin
      or else SCK_Pin in Reset_Pin | LED_Pin | TX_Pin | RX_Pin
      or else Reset_Pin in LED_Pin | TX_Pin | RX_Pin
      or else LED_Pin in TX_Pin | RX_Pin,
      "two things on one pin");
end ISP_Wiring;
