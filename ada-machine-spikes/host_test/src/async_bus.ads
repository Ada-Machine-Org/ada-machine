--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Async_Bus -- the wiring of TODO.md #13's async check (README §8.5):
--  three devices on one SPI port behind Machine.Async.Bus_Claim. Sensor
--  and Radio speak Motorola, Display speaks TI SSP, so a grant to or from
--  Display switches the interface (§8.6 Tier B) and has to wait for the
--  shifter. SPARK, so GNATprove analyzes the arbiter through it.
with Machine.SPI;
with Machine.Generic_Critical_Section;
with Machine.Async.Bus_Claim;
with Mock_Async_Port, Mock_Critical;

package Async_Bus
  with SPARK_Mode
is
   package Critical is new Machine.Generic_Critical_Section
     (Mask_State => Mock_Critical.Mask_State,
      Enter      => Mock_Critical.Enter,
      Leave      => Mock_Critical.Leave);

   Motorola : constant Machine.SPI.Config :=
     (Format => Machine.SPI.Motorola, others => <>);
   TI : constant Machine.SPI.Config :=
     (Format => Machine.SPI.TI_SSP, others => <>);

   package Arbiter is new Machine.Async.Bus_Claim
     (Config         => Machine.SPI.Config,
      Status_Kind    => Machine.SPI.Transaction_Status,
      Ok_Status      => Machine.SPI.Ok,
      Busy_Status    => Machine.SPI.Busy,
      Device         => Mock_Async_Port.Peer,
      Critical       => Critical,
      Initial_Config => Motorola,
      Apply          => Mock_Async_Port.Apply,
      Is_Idle        => Mock_Async_Port.Is_Idle,
      On_Grant       => Mock_Async_Port.On_Grant);

   package Sensor  is new Arbiter.Generic_Device_Claim (Mock_Async_Port.Sensor,  Motorola);
   package Display is new Arbiter.Generic_Device_Claim (Mock_Async_Port.Display, TI);
   package Radio   is new Arbiter.Generic_Device_Claim (Mock_Async_Port.Radio,   Motorola);
end Async_Bus;
