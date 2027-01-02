--  SPDX-License-Identifier: Apache-2.0
--
--  The demo with the BME280, the same for each family and each bus. It writes
--  four lines. Every simulator has a sensor with the registers in
--  common/bme280_registers.txt, so every family writes the same.

with HAL.Register_Bus;

generic
   with package Bus is new HAL.Register_Bus (<>);
   with procedure Put_Line (Item : String);
procedure BME280_Check
with SPARK_Mode;
