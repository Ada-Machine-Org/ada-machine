--  SPDX-License-Identifier: Apache-2.0
--
--  A BME280 at SERCOM2 as I2C controller: SDA is PA12, SCL is PA13. The
--  simulator has devices for what can go wrong, too.

with Board;
with BME280_Check;
with HAL;
with HAL.I2C_Bus;
with HAL.I2C_Registers;
with SAMD_HAL.Clocks;
with SAMD_HAL.I2C;
with SAMD_HAL.Pins;
with SAMD_PAC.PORT;
with SAMD_PAC.SERCOM;

procedure Demo_I2C
  with SPARK_Mode
is
   package I2C is new SAMD_HAL.I2C (SAMD_PAC.SERCOM.SERCOM2);
   package Bus is new HAL.I2C_Bus (I2C.Write, I2C.Read, I2C.Write_Read);
   package Sensor is new HAL.I2C_Registers (Bus, Address => 16#76#);
   procedure Check is new
     BME280_Check (Sensor.Registers, Board.Output.Put_Line);

   procedure Try (Address : HAL.I2C_Address; Name : String)
   with Pre => Name'Length <= 20;
   --  Writes one byte to Address

   procedure Try (Address : HAL.I2C_Address; Name : String) is
      Status : HAL.Bus_Status;
   begin
      I2C.Write (Address, [0 => 16#D0#], Status);
      Board.Output.Put (Name);
      Board.Output.Put (": ");
      Board.Output.Put_Line (Board.Image (Status));
   end Try;

   Status : HAL.Bus_Status;
begin
   Board.Start_Console;

   --  Without the clock the SERCOM does not end its reset
   SAMD_HAL.Clocks.Enable_Registers (2);
   I2C.Configure (Board.Clock, Speed => 400_000, Status => Status);
   Board.Output.Put ("without clock: ");
   Board.Output.Put_Line (Board.Image (Status));

   SAMD_HAL.Clocks.Enable_SERCOM (2);
   SAMD_HAL.Pins.Connect (SAMD_HAL.Pins.A, 12, SAMD_PAC.PORT.PMUXE_C);
   SAMD_HAL.Pins.Connect (SAMD_HAL.Pins.A, 13, SAMD_PAC.PORT.PMUXE_C);
   I2C.Configure (Board.Clock, Speed => 400_000, Status => Status);
   Board.Output.Put ("configured: ");
   Board.Output.Put_Line (Board.Image (Status));

   Check;
   Try (16#20#, "nobody");
   Try (16#11#, "other controller");
   Try (16#12#, "wrong START or STOP");
   Try (16#13#, "SCL stays low");

   --  The bus works again after a reset of the SERCOM
   I2C.Configure (Board.Clock, Speed => 100_000, Status => Status);
   Try (16#76#, "sensor");
   Board.Output.Put_Line ("DONE");
   Board.Console.Flush;
end Demo_I2C;
