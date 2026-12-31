--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Rx_Wiring -- which ATmega328P pin goes where on the RX-F801. This file is
--  the only one that says so.
--
--  The pin table was supplied by the project's owner in December 2026. It
--  agrees with the flashing guides, which name channels 5 to 7 as MOSI, MISO
--  and SCK of the programming connector. On a board, the radio's lines, the
--  LED, the outputs of channels 1, 2 and 5 to 7, the bind jumper and the
--  pads RX and TX have proved right.
with ATmega328P; use ATmega328P;
package Rx_Wiring
  with Pure, SPARK_Mode
is
   --  To the CC2500. PD4 is also XCK0, but USART0 cannot serve as the SPI
   --  master: its data pins are PD0 and PD1.
   Radio_CS_Pin   : constant Pin_Id := PD2;    --  CSN
   Radio_GDO0_Pin : constant Pin_Id := PD3;    --  also INT1
   Radio_SCK_Pin  : constant Pin_Id := PD4;    --  SCLK
   Radio_MOSI_Pin : constant Pin_Id := PD5;    --  SI
   Radio_MISO_Pin : constant Pin_Id := PD6;    --  SO

   LED_Pin       : constant Pin_Id := PC3;     --  High = on

   --  USART0, on the pads RX and TX, without an inverter. The boot loader takes
   --  updates there. This firmware does not use them yet: both stay inputs, as
   --  after reset.
   Telemetry_Pin : constant Pin_Id := PD0;     --  RXD, from the sensor hub
   SBUS_Pin      : constant Pin_Id := PD1;     --  TXD

   Servo_1_Pin : constant Pin_Id := PD7;
   Servo_2_Pin : constant Pin_Id := PB0;
   Servo_3_Pin : constant Pin_Id := PB1;
   Servo_4_Pin : constant Pin_Id := PB2;       --  original firmware: also PPM
   Servo_5_Pin : constant Pin_Id := PB3;       --  programming: MOSI
   Servo_6_Pin : constant Pin_Id := PB4;       --  programming: MISO
   Servo_7_Pin : constant Pin_Id := PB5;       --  programming: SCK
   --  Shorted to GND at power-up, channel 8 is the bind jumper.
   Servo_8_Pin : constant Pin_Id := PC0;
end Rx_Wiring;
