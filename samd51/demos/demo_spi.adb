--  SPDX-License-Identifier: Apache-2.0
--
--  A BME280 at SERCOM1 as SPI controller: SDI of the sensor is at PA16, SCK at
--  PA17, CSB at PA18 and SDO at PA19

with Board;
with BME280_Check;
with HAL;
with HAL.SPI_Bus;
with HAL.SPI_Registers;
with SAMD_HAL.Clocks;
with SAMD_HAL.Pins;
with SAMD_HAL.SERCOM_Values;
with SAMD_HAL.SPI;
with SAMD_PAC.PORT;
with SAMD_PAC.SERCOM;

procedure Demo_SPI
  with SPARK_Mode
is
   package SPI is new
     SAMD_HAL.SPI
       (SAMD_PAC.SERCOM.SERCOM1,
        Output_Pads => SAMD_HAL.SERCOM_Values.Data_0_Clock_1,
        Input_Pad   => SAMD_PAC.SERCOM.PAD3);

   procedure Select_Sensor;
   procedure Release_Sensor;

   procedure Select_Sensor is
   begin
      SAMD_HAL.Pins.Set (SAMD_HAL.Pins.A, 18, High => False);
   end Select_Sensor;

   procedure Release_Sensor is
   begin
      SAMD_HAL.Pins.Set (SAMD_HAL.Pins.A, 18, High => True);
   end Release_Sensor;

   package Bus is new
     HAL.SPI_Bus (SPI.Transfer, Select_Sensor, Release_Sensor);
   package Sensor is new HAL.SPI_Registers (Bus);
   procedure Check is new
     BME280_Check (Sensor.Registers, Board.Output.Put_Line);

   Status : HAL.Bus_Status;
begin
   Board.Start_Console;
   SAMD_HAL.Clocks.Enable_SERCOM (1);
   SAMD_HAL.Pins.Make_Output (SAMD_HAL.Pins.A, 18, High => True);
   SAMD_HAL.Pins.Connect (SAMD_HAL.Pins.A, 16, SAMD_PAC.PORT.PMUXE_C);
   SAMD_HAL.Pins.Connect (SAMD_HAL.Pins.A, 17, SAMD_PAC.PORT.PMUXE_C);
   SAMD_HAL.Pins.Connect (SAMD_HAL.Pins.A, 19, SAMD_PAC.PORT.PMUXE_C);

   SPI.Configure (Board.Clock, 8_000_000, HAL.Mode_0, Status);
   Board.Output.Put ("configured: ");
   Board.Output.Put_Line (Board.Image (Status));
   Check;

   --  The sensor works with both modes
   SPI.Configure (Board.Clock, 1_000_000, HAL.Mode_3, Status);
   Check;
   Board.Output.Put_Line ("DONE");
   Board.Console.Flush;
end Demo_SPI;
