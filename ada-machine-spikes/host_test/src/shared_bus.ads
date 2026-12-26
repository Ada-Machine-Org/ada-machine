--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Shared_Bus -- the wiring of TODO.md #13's contention check: two drivers
--  on one I2C bus behind one Machine.Blocking.Bus_Claim arbiter, wired the
--  way README §8.5 prescribes -- one arbiter per bus, one device view per
--  device, the same arbiter for both:
--    Sensor   the portable BME280 driver, at 400 kHz
--    Scratch  a raw register-map binding to a second device, at 100 kHz
--  plus Scratch_From_ISR, the same device wired with Try_Acquire as a
--  driver called from interrupt context would be (rule 3).
--
--  SPARK: GNATprove analyzes the arbiter and the bindings through these
--  instances, so their ghost "released on every path" postconditions are
--  proved here, over a real arbiter. The checks themselves (Claim_Checks)
--  only drive and print.
with Machine.I2C;
with Machine.Generic_Critical_Section, Machine.Generic_Clock;
with Machine.Blocking.Generic_I2C_Master, Machine.Blocking.Generic_Delays;
with Machine.Blocking.Bus_Claim;
with Machine.Regmap.Generic_I2C_Binding;
with Mock_I2C_Bus, Mock_Critical, Ticking_Clock, Mock_Delays;
with BME280;

package Shared_Bus
  with SPARK_Mode
is
   use type Machine.I2C.Transaction_Status;

   package Critical is new Machine.Generic_Critical_Section
     (Mask_State => Mock_Critical.Mask_State,
      Enter      => Mock_Critical.Enter,
      Leave      => Mock_Critical.Leave);

   package Clock is new Machine.Generic_Clock
     (Ticks            => Ticking_Clock.Ticks,
      Ticks_Per_Second => Ticking_Clock.Ticks_Per_Second,
      Now              => Ticking_Clock.Now);

   package Bus is new Machine.Blocking.Generic_I2C_Master
     (Write      => Mock_I2C_Bus.Write,
      Write_Read => Mock_I2C_Bus.Write_Read);

   --  One arbiter for the bus. It starts at 100 kHz; Apply is the L2's
   --  reconfiguration (here: the mock's speed).
   package Arbiter is new Machine.Blocking.Bus_Claim
     (Config           => Machine.I2C.Config,
      Status_Kind      => Machine.I2C.Transaction_Status,
      Ok_Status        => Machine.I2C.Ok,
      Busy_Status      => Machine.I2C.Busy,
      Timed_Out_Status => Machine.I2C.Timed_Out,
      Critical         => Critical,
      Clock            => Clock,
      Initial_Config   => (Speed => Machine.I2C.Standard_Mode),
      Apply            => Mock_I2C_Bus.Set_Speed,
      Timeout_Ms       => 20);

   Sensor_Config  : constant Machine.I2C.Config :=
     (Speed => Machine.I2C.Fast_Mode);
   Scratch_Config : constant Machine.I2C.Config :=
     (Speed => Machine.I2C.Standard_Mode);

   package Sensor_Claim  is new Arbiter.Generic_Device_Claim (Sensor_Config);
   package Scratch_Claim is new Arbiter.Generic_Device_Claim (Scratch_Config);

   --  The device views, plus a trace note each so the checks can see
   --  where every claim began and ended (Mock_I2C_Bus.Trace).
   procedure Sensor_Acquire (Status : in out Machine.I2C.Transaction_Status);
   procedure Sensor_Release;
   procedure Scratch_Acquire (Status : in out Machine.I2C.Transaction_Status);
   procedure Scratch_Try_Acquire
     (Status : in out Machine.I2C.Transaction_Status);
   procedure Scratch_Release;

   package Sensor_Regs is new Machine.Regmap.Generic_I2C_Binding
     (Bus            => Bus,
      Device_Address => Mock_I2C_Bus.BME280_Address,
      Acquire        => Sensor_Acquire,
      Release        => Sensor_Release);

   package Wait is new Machine.Blocking.Generic_Delays
     (Delay_Us => Mock_Delays.Delay_Us,
      Delay_Ms => Mock_Delays.Delay_Ms);

   package Sensor is new BME280 (Regs => Sensor_Regs.As_Device, Wait => Wait);

   package Scratch is new Machine.Regmap.Generic_I2C_Binding
     (Bus            => Bus,
      Device_Address => Mock_I2C_Bus.Scratch_Address,
      Acquire        => Scratch_Acquire,
      Release        => Scratch_Release);

   package Scratch_From_ISR is new Machine.Regmap.Generic_I2C_Binding
     (Bus            => Bus,
      Device_Address => Mock_I2C_Bus.Scratch_Address,
      Acquire        => Scratch_Try_Acquire,
      Release        => Scratch_Release);
end Shared_Bus;
