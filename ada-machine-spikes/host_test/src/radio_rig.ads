--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Radio_Rig -- Radio_Checks and Report_Store as the RX-F801 has them, on a
--  simulated radio chip and a simulated EEPROM.
with Machine; use Machine;
with Machine.Blocking.Bitbang_SPI, Machine.Blocking.Generic_Delays;
with Machine.GPIO.Generic_Digital_In, Machine.GPIO.Generic_Digital_Out;
with Machine.NVM.Generic_Byte_Memory;
with Machine.SPI.Generic_Chip_Select;
with CC2500;
with Mock_CC2500;
with Radio_Checks, Report_Store;
package Radio_Rig
  with SPARK_Mode => Off     --  drives the non-SPARK Mock_CC2500
is
   package SCK  is new Machine.GPIO.Generic_Digital_Out (Mock_CC2500.Set_SCK);
   package MOSI is new Machine.GPIO.Generic_Digital_Out (Mock_CC2500.Set_MOSI);
   package MISO is new Machine.GPIO.Generic_Digital_In (Mock_CC2500.SO);
   package CSN  is new Machine.GPIO.Generic_Digital_Out (Mock_CC2500.Set_CS);
   package GDO0 is new Machine.GPIO.Generic_Digital_In (Mock_CC2500.GDO0);
   package SPI  is new Machine.Blocking.Bitbang_SPI (SCK, MOSI, MISO);
   package CS   is new Machine.SPI.Generic_Chip_Select
     (CSN, Machine.SPI.Active_Low);
   package Wait is new Machine.Blocking.Generic_Delays
     (Mock_CC2500.Delay_Us, Mock_CC2500.Delay_Ms);
   package Radio is new CC2500 (SPI.As_Blocking, CS, Wait);
   package Checks is new Radio_Checks
     (CS, Wait, Radio, MISO, GDO0, Mock_CC2500.Pull_SO_Up,
      Mock_CC2500.Discharge_SO, Mock_CC2500.Hold_Interrupts,
      Mock_CC2500.Allow_Interrupts, Mock_CC2500.Ticks, 2_000,
      Mock_CC2500.Now);

   type EEPROM_Address is range 0 .. 1_023;
   EEPROM   : Byte_Array (1 .. 1_024) := (others => 16#FF#);
   Writes   : Natural := 0;
   Mistakes : Natural := 0;                   --  access while busy

   function Is_Ready return Boolean;
   procedure Read (From : EEPROM_Address; Data : out Byte);
   procedure Start_Write (To : EEPROM_Address; Data : Byte);
   package Memory is new Machine.NVM.Generic_Byte_Memory
     (EEPROM_Address, Is_Ready, Read, Start_Write);
   package Store is new Report_Store (Memory);
end Radio_Rig;
