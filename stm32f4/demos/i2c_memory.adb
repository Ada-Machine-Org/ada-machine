--  SPDX-License-Identifier: Apache-2.0
--
--  A memory of 256 bytes at I2C1. Reads 1 to 6 bytes at once, because the chip
--  needs another sequence for 1, 2 and more bytes. Then the errors: an address
--  that nobody has, a lost arbitration, a flag for a bus error with and without
--  a reason, and a device that holds the clock. The devices are in
--  models/strict.cs.

with HAL;
with HAL.Text;
with STM32_HAL.I2C_Controller;
with STM32_HAL.Pin;
with STM32_HAL.Port_A;
with STM32_HAL.Port_B;
with STM32_HAL.Serial;
with STM32_PAC.I2C;
with STM32_PAC.USART;

procedure I2C_Memory
  with SPARK_Mode
is
   use type HAL.Bus_Status;
   use type HAL.Storage_Array;
   use type HAL.Storage_Element;
   use type HAL.Storage_Offset;

   package TX is new STM32_HAL.Pin (STM32_HAL.Port_A.Port, 2);
   package SCL is new STM32_HAL.Pin (STM32_HAL.Port_B.Port, 8);
   package SDA is new STM32_HAL.Pin (STM32_HAL.Port_B.Port, 9);
   package Port is new STM32_HAL.Serial (STM32_PAC.USART.USART2);
   package Output is new HAL.Text (Port.Write);
   package Controller is new
     STM32_HAL.I2C_Controller (STM32_PAC.I2C.I2C1, Polls => 20_000);

   APB1   : constant := 42_000_000;
   Memory : constant HAL.I2C_Address := 16#50#;
   First  : constant := 16#20#;
   Text   : constant HAL.Storage_Array (1 .. 6) := [11, 22, 33, 44, 55, 66];

   procedure Report (Step : String; Good : Boolean);
   procedure Wait_For_Memory;

   procedure Report (Step : String; Good : Boolean) is
   begin
      Output.Put_Line (Step & (if Good then ": good" else ": FAILED"));
   end Report;

   --  While the memory stores bytes, it has no acknowledge for its address
   procedure Wait_For_Memory is
      Status : HAL.Bus_Status;
   begin
      for Try in 1 .. 1_000 loop
         Controller.Write (Memory, [1 => First], Status);
         if Status = HAL.Ok then
            Report ("memory was busy", Try > 1);
            return;
         end if;
      end loop;
      Report ("memory", False);
   end Wait_For_Memory;

   Status : HAL.Bus_Status;
   Data   : HAL.Storage_Array (1 .. 6);
begin
   TX.Configure_Function (7);
   Port.Configure (Clock => APB1, Baud => 115_200);
   SCL.Configure_Function (4, Open_Drain => True, Pull_Up => True);
   SDA.Configure_Function (4, Open_Drain => True, Pull_Up => True);
   Controller.Configure (Clock => APB1, Speed => 100_000);

   Controller.Write (Memory, [1 => First] & Text, Status);
   Report ("write", Status = HAL.Ok);
   Wait_For_Memory;

   for Length in HAL.Storage_Offset range 1 .. 6 loop
      Data := [others => 0];
      Controller.Write_Read
        (Memory, [1 => First], Data (1 .. Length), Status);
      Report
        ("read" & Length'Image,
         Status = HAL.Ok and then Data (1 .. Length) = Text (1 .. Length));
   end loop;
   Controller.Write (Memory, [1 => First], Status);
   Controller.Read (Memory, Data (1 .. 3), Status);
   Report
     ("read after STOP",
      Status = HAL.Ok and then Data (1 .. 3) = Text (1 .. 3));

   Controller.Write (16#11#, [1, 2], Status);
   Report ("no device", Status = HAL.No_Acknowledge);
   Controller.Write (16#34#, [1, 2], Status);
   Report ("other controller", Status = HAL.Arbitration_Lost);
   Controller.Write_Read (16#35#, [1 => 16#D0#], Data (1 .. 1), Status);
   Report
     ("bus error without a reason", Status = HAL.Ok and then Data (1) = 16#60#);
   Controller.Read (16#36#, Data, Status);
   Report ("bus error", Status = HAL.Bus_Error);
   Controller.Configure (Clock => APB1, Speed => 100_000);
   Controller.Read (16#33#, Data, Status);
   Report ("clock is held", Status = HAL.Timeout);
   Controller.Configure (Clock => APB1, Speed => 100_000);
   Controller.Write_Read (Memory, [1 => First], Data, Status);
   Report ("after the errors", Status = HAL.Ok and then Data = Text);
   Output.Put_Line ("DONE");
end I2C_Memory;
