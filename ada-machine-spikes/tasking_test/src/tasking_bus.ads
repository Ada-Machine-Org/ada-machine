--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Tasking_Bus -- the wiring of TODO.md #13's tasking check (README §8.5):
--  three devices on one SPI port behind Machine.Tasking.Bus_Claim. Sensor
--  and Radio speak Motorola, Display speaks TI SSP, so a hand-over to or
--  from Display switches the interface (§8.6 Tier B) and has to wait for
--  the shifter. One arbiter per scenario, so each starts from a known
--  state. SPARK, so GNATprove analyzes the arbiter through it.
with System;
with Machine.SPI;
with Machine.Tasking.Bus_Claim;
with Mock_Tasking_Port; use Mock_Tasking_Port;

package Tasking_Bus
  with SPARK_Mode
is
   Cfg_Motorola : constant Machine.SPI.Config :=
     (Format => Machine.SPI.Motorola, others => <>);
   Cfg_TI : constant Machine.SPI.Config :=
     (Format => Machine.SPI.TI_SSP, others => <>);

   Cfg_Of : constant array (Peer) of Machine.SPI.Config :=
     (Sensor => Cfg_Motorola, Display => Cfg_TI, Radio => Cfg_Motorola);


   --  Contention by three tasks; generous timeout, CI machines are slow.
   package Stress is new Machine.Tasking.Bus_Claim
     (Config           => Machine.SPI.Config,
      Status_Kind      => Machine.SPI.Transaction_Status,
      Ok_Status        => Machine.SPI.Ok,
      Busy_Status      => Machine.SPI.Busy,
      Timed_Out_Status => Machine.SPI.Timed_Out,
      Device           => Peer,
      Initial_Config   => Cfg_Motorola,
      Apply            => Mock_Tasking_Port.Apply,
      Is_Idle          => Mock_Tasking_Port.Is_Idle,
      Timeout_Ms       => 5_000,
      Poll_Period_Us   => 100);

   --  Hand-over order: the main task holds, two tasks queue.
   package Order is new Machine.Tasking.Bus_Claim
     (Config           => Machine.SPI.Config,
      Status_Kind      => Machine.SPI.Transaction_Status,
      Ok_Status        => Machine.SPI.Ok,
      Busy_Status      => Machine.SPI.Busy,
      Timed_Out_Status => Machine.SPI.Timed_Out,
      Device           => Peer,
      Initial_Config   => Cfg_Motorola,
      Apply            => Mock_Tasking_Port.Apply,
      Is_Idle          => Mock_Tasking_Port.Is_Idle,
      Timeout_Ms       => 5_000,
      Poll_Period_Us   => 100);

   --  Deadlines: a short timeout, and Timeout_Ms = 0.
   package Short is new Machine.Tasking.Bus_Claim
     (Config           => Machine.SPI.Config,
      Status_Kind      => Machine.SPI.Transaction_Status,
      Ok_Status        => Machine.SPI.Ok,
      Busy_Status      => Machine.SPI.Busy,
      Timed_Out_Status => Machine.SPI.Timed_Out,
      Device           => Peer,
      Initial_Config   => Cfg_Motorola,
      Apply            => Mock_Tasking_Port.Apply,
      Is_Idle          => Mock_Tasking_Port.Is_Idle,
      Timeout_Ms       => 30);

   package Zero is new Machine.Tasking.Bus_Claim
     (Config           => Machine.SPI.Config,
      Status_Kind      => Machine.SPI.Transaction_Status,
      Ok_Status        => Machine.SPI.Ok,
      Busy_Status      => Machine.SPI.Busy,
      Timed_Out_Status => Machine.SPI.Timed_Out,
      Device           => Peer,
      Initial_Config   => Cfg_Motorola,
      Apply            => Mock_Tasking_Port.Apply,
      Is_Idle          => Mock_Tasking_Port.Is_Idle,
      Timeout_Ms       => 0);

   --  Ceiling below a caller's priority: the runtime must refuse the call.
   package Low_Ceiling is new Machine.Tasking.Bus_Claim
     (Config           => Machine.SPI.Config,
      Status_Kind      => Machine.SPI.Transaction_Status,
      Ok_Status        => Machine.SPI.Ok,
      Busy_Status      => Machine.SPI.Busy,
      Timed_Out_Status => Machine.SPI.Timed_Out,
      Device           => Peer,
      Initial_Config   => Cfg_Motorola,
      Ceiling          => System.Default_Priority);

   --  The per-device view, as a driver or regmap binding would take it.
   package Sensor_Claim is new Stress.Generic_Device_Claim
     (Mock_Tasking_Port.Sensor, Cfg_Motorola);
   package Display_Claim is new Stress.Generic_Device_Claim
     (Mock_Tasking_Port.Display, Cfg_TI);
   package Radio_Claim is new Stress.Generic_Device_Claim
     (Mock_Tasking_Port.Radio, Cfg_Motorola);
end Tasking_Bus;
