--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Test_Board -- the RX-F801 for the test of its radio chip. The pins are
--  those of spike 5 (Rx_Wiring). Its servo pins are not touched: they stay
--  the inputs that they are after reset.
with ATmega328P.Critical_Section, ATmega328P.Delays, ATmega328P.EEPROM;
with ATmega328P.Generic_Pin, ATmega328P.Timer1;
with CC2500;
with Machine.Blocking.Bitbang_SPI, Machine.Blocking.Generic_Delays;
with Machine.GPIO.Generic_Digital_In, Machine.GPIO.Generic_Digital_Out;
with Machine.NVM.Generic_Byte_Memory;
with Machine.SPI.Generic_Chip_Select;
with Radio_Checks, Report_Store;
with Rx_Wiring; use Rx_Wiring;

package Test_Board
  with SPARK_Mode
is
   package SCK_Pin  is new ATmega328P.Generic_Pin (Radio_SCK_Pin);
   package MOSI_Pin is new ATmega328P.Generic_Pin (Radio_MOSI_Pin);
   package MISO_Pin is new ATmega328P.Generic_Pin (Radio_MISO_Pin);
   package CS_Pin   is new ATmega328P.Generic_Pin (Radio_CS_Pin);
   package GDO0_Pin is new ATmega328P.Generic_Pin (Radio_GDO0_Pin);
   package LED      is new ATmega328P.Generic_Pin (LED_Pin);

   package SCK    is new Machine.GPIO.Generic_Digital_Out (SCK_Pin.Set);
   package MOSI   is new Machine.GPIO.Generic_Digital_Out (MOSI_Pin.Set);
   package MISO   is new Machine.GPIO.Generic_Digital_In  (MISO_Pin.Get);
   package CS_Out is new Machine.GPIO.Generic_Digital_Out (CS_Pin.Set);
   package GDO0   is new Machine.GPIO.Generic_Digital_In  (GDO0_Pin.Get);

   package SPI is new Machine.Blocking.Bitbang_SPI (SCK, MOSI, MISO);
   package CS  is new Machine.SPI.Generic_Chip_Select
     (CS_Out, Machine.SPI.Active_Low);
   package Wait is new Machine.Blocking.Generic_Delays
     (Delay_Us => ATmega328P.Delays.Delay_Us,
      Delay_Ms => ATmega328P.Delays.Delay_Ms);
   package Radio is new CC2500 (SPI.As_Blocking, CS, Wait);

   procedure Pull_SO_Up (On : Boolean);
   procedure Discharge_SO;
   procedure Hold_Interrupts;
   procedure Allow_Interrupts;

   package Checks is new Radio_Checks
     (CS, Wait, Radio, MISO, GDO0, Pull_SO_Up, Discharge_SO,
      Hold_Interrupts, Allow_Interrupts,
      Ticks        => ATmega328P.Timer1.Ticks,
      Ticks_Per_Ms => ATmega328P.Timer1.Ticks_Per_Ms,
      Now          => ATmega328P.Timer1.Now);

   package Memory is new Machine.NVM.Generic_Byte_Memory
     (Address     => ATmega328P.EEPROM.Address,
      Is_Ready    => ATmega328P.EEPROM.Is_Ready,
      Read        => ATmega328P.EEPROM.Read,
      Start_Write => ATmega328P.EEPROM.Start_Write);
   package Store is new Report_Store (Memory);

   --  Pins, clock and interrupts; the LED is on.
   procedure Setup;

private
   procedure Timer1_Overflow
     with Export, External_Name => "__vector_13";
   pragma Machine_Attribute (Timer1_Overflow, "signal");
end Test_Board;
