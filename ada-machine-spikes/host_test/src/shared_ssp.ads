--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Shared_SSP -- the wiring of TODO.md #14's Tier B check (README §8.6):
--  one port with two interfaces of the SPI class (Motorola, TI SSP), two
--  devices each needing a different one, and the #13 bus-claim arbiter
--  switching between them. The arbiter's Config selects the interface;
--  its Apply is "Disable, Enable (Cfg)" and it waits for Is_Idle before
--  calling it. No new signature: just Bus_Claim's formals.
--
--  SPARK, like Shared_Bus: GNATprove analyzes the arbiter and the SPI
--  bindings through these instances.
with Machine.SPI, Machine.SPI.Generic_Chip_Select;
with Machine.GPIO.Generic_Digital_Out;
with Machine.Generic_Critical_Section, Machine.Generic_Clock;
with Machine.Blocking.Generic_SPI_Master;
with Machine.Blocking.Bus_Claim;
with Machine.Regmap.Generic_SPI_Binding;
with Mock_SSP, Mock_Critical, Ticking_Clock;

package Shared_SSP
  with SPARK_Mode
is
   package Critical is new Machine.Generic_Critical_Section
     (Mask_State => Mock_Critical.Mask_State,
      Enter      => Mock_Critical.Enter,
      Leave      => Mock_Critical.Leave);

   package Clock is new Machine.Generic_Clock
     (Ticks            => Ticking_Clock.Ticks,
      Ticks_Per_Second => Ticking_Clock.Ticks_Per_Second,
      Now              => Ticking_Clock.Now);

   package Bus is new Machine.Blocking.Generic_SPI_Master
     (Exchange => Mock_SSP.Exchange);

   Config_A : constant Machine.SPI.Config :=
     (Format => Machine.SPI.Motorola, others => <>);
   Config_B : constant Machine.SPI.Config :=
     (Format => Machine.SPI.TI_SSP, others => <>);

   package Arbiter is new Machine.Blocking.Bus_Claim
     (Config           => Machine.SPI.Config,
      Status_Kind      => Machine.SPI.Transaction_Status,
      Ok_Status        => Machine.SPI.Ok,
      Busy_Status      => Machine.SPI.Busy,
      Timed_Out_Status => Machine.SPI.Timed_Out,
      Critical         => Critical,
      Clock            => Clock,
      Initial_Config   => Config_A,           --  the port comes up Motorola
      Apply            => Mock_SSP.Switch,
      Is_Idle          => Mock_SSP.Is_Idle,
      Timeout_Ms       => 20);

   package Claim_A is new Arbiter.Generic_Device_Claim (Config_A);
   package Claim_B is new Arbiter.Generic_Device_Claim (Config_B);

   package Pin_A is new Machine.GPIO.Generic_Digital_Out (Set => Mock_SSP.Set_CS_A);
   package Pin_B is new Machine.GPIO.Generic_Digital_Out (Set => Mock_SSP.Set_CS_B);
   package CS_A is new Machine.SPI.Generic_Chip_Select
     (Pin => Pin_A, Polarity => Machine.SPI.Active_Low);
   package CS_B is new Machine.SPI.Generic_Chip_Select
     (Pin => Pin_B, Polarity => Machine.SPI.Active_Low);

   package Dev_A is new Machine.Regmap.Generic_SPI_Binding
     (Bus => Bus, CS => CS_A,
      Acquire => Claim_A.Acquire, Release => Claim_A.Release);
   package Dev_B is new Machine.Regmap.Generic_SPI_Binding
     (Bus => Bus, CS => CS_B,
      Acquire => Claim_B.Acquire, Release => Claim_B.Release);
   package Dev_B_From_ISR is new Machine.Regmap.Generic_SPI_Binding
     (Bus => Bus, CS => CS_B,
      Acquire => Claim_B.Try_Acquire, Release => Claim_B.Release);
end Shared_SSP;
