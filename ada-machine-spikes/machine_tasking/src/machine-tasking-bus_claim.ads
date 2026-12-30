--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  §8.5 bus claim, tasking execution model (Ravenscar/Jorvik): one
--  arbiter per shared bus (D7), instantiated by the application or the
--  L6 board description at library level, never by a driver. The claim
--  state lives in one protected object, so tasks and interrupt handlers
--  see the same claim without a §14.4 critical section.
--
--  Waiting without entries. Acquire waits up to Timeout_Ms, but neither
--  Ravenscar nor Jorvik allows a timed entry call (No_Select_Statements),
--  and Ravenscar allows only one task queued per entry. So, as in
--  Generic_DMA_SPI, the waiting task polls a protected function in a
--  "delay until" loop, every Poll_Period_Us at most, until its deadline.
--  The order of grants is not left to whoever polls first: a waiter is
--  queued in the protected object (one pending slot per device, as in
--  Machine.Async.Bus_Claim) and the releasing call hands the bus over
--  round-robin, starting after the last holder. Polling only adds up to
--  one Poll_Period_Us of latency after the hand-over; the wait is bounded
--  by (devices - 1) tenures plus that latency. On the deadline the waiter
--  withdraws atomically; a hand-over that raced with the deadline is
--  kept, not lost. Try_Acquire never jumps the queue.
--
--  Configuration and interfaces (§8.6 Tier B): Apply and Is_Idle run in
--  the task that holds the bus, *outside* the protected object, so they
--  may take as long as the hardware needs and never stretch a protected
--  action. Acquire waits for Is_Idle within the same deadline; if the
--  shifter does not become idle in time, the bus is handed on and the
--  caller gets Timed_Out, with nothing reconfigured.
--
--  Ceiling (README §19 Q12, Jorvik ceiling policy): the protected object
--  runs at the Ceiling formal (Ceiling_Locking is part of both profiles).
--  It must be at least the active priority of every caller: the default,
--  System.Priority'Last, covers every task and masks no interrupt. A
--  board where an interrupt handler calls Try_Acquire/Release (rule 3)
--  sets Ceiling to that handler's Interrupt_Priority; a caller above the
--  ceiling gets Program_Error from the runtime (a ceiling violation).
--  Each protected action is a scan over the Device flags, nothing else,
--  so a high ceiling costs at most that much interrupt latency.
--
--  No ghost Held here, unlike the blocking and async arbiters: a ghost
--  global written by several tasks would itself be an unsynchronized
--  object and fail SPARK's concurrency check in every tasking program.
--  The caller-side ghost (the regmap bindings' Claimed) still applies.
with System;
with Machine.Blocking;
with Machine.Generic_Bus_Claim;
generic
   type Config is private;              --  Machine.I2C.Config, Machine.SPI.Config
   type Status_Kind is (<>);            --  the class's Transaction_Status
   Ok_Status        : Status_Kind;      --  ... and its three relevant values
   Busy_Status      : Status_Kind;
   Timed_Out_Status : Status_Kind;
   type Device is (<>);                 --  the claimants on this bus
   Initial_Config : Config;         --  the configuration the bus is enabled in
   with procedure Apply (Cfg : Config) is null;
                                    --  reconfigure the L2 peripheral; runs in
                                    --  the claiming task (or ISR, for a
                                    --  Try_Acquire there), outside the
                                    --  protected object
   with function Is_Idle return Boolean is Machine.Blocking.Always_Idle;
                                    --  shifter idle? Apply runs only then
   Ceiling : System.Any_Priority := System.Priority'Last;
                                    --  the protected object's priority, see above
   Timeout_Ms : Milliseconds := 100;     --  Acquire's wait (claim + idle);
                                    --  0 = Busy at once, never waits
   Poll_Period_Us : Microseconds := 1_000;
                                    --  how often a waiting task looks again
package Machine.Tasking.Bus_Claim
  with SPARK_Mode
is

   --  Wait (up to Timeout_Ms) for the bus, then switch the configuration
   --  if needed. Busy if Dev already holds or awaits the bus (rule 2), or
   --  at once when Timeout_Ms = 0; Timed_Out when the deadline passes.
   --  Potentially blocking: tasks only, never from a protected action or
   --  an interrupt handler.
   procedure Acquire (Dev : Device; Cfg : Config; Status : in out Status_Kind)
     with Post => (if Status'Old /= Ok_Status
                   then Status = Status'Old)                 --  §7.1 rule 1
                  and then Status in Ok_Status | Busy_Status
                                   | Timed_Out_Status | Status'Old;

   --  Never waits (rule 3): granted now, or Busy. Busy also while another
   --  device is queued, and when a switch is needed but the shifter is
   --  not idle. Callable from an interrupt handler at or below Ceiling.
   procedure Try_Acquire (Dev : Device; Cfg : Config;
                          Status : in out Status_Kind)
     with Post => (if Status'Old /= Ok_Status
                   then Status = Status'Old)
                  and then Status in Ok_Status | Busy_Status | Status'Old;

   --  Gives the bus up and hands it to the next waiter, round-robin.
   --  Teardown (§7.1 rule 8): no status. A Release by a device that does
   --  not hold the bus changes nothing.
   procedure Release (Dev : Device);

   --  Observation for tests and diagnostics.
   function Is_Claimed return Boolean with Volatile_Function;
   function Holds (Dev : Device) return Boolean with Volatile_Function;
   function Is_Pending (Dev : Device) return Boolean with Volatile_Function;

   --  Per-device view: binds one device and its Config, giving the
   --  "Acquire (Status) / Release" formals a driver or a regmap binding
   --  takes (§8.5, §14.1). One instance per device on the bus.
   generic
      Dev           : Device;
      Device_Config : Config;
   package Generic_Device_Claim
     with SPARK_Mode
   is
      procedure Acquire (Status : in out Status_Kind)
        with Post => (if Status'Old /= Ok_Status then Status = Status'Old);
      procedure Try_Acquire (Status : in out Status_Kind)
        with Post => (if Status'Old /= Ok_Status then Status = Status'Old);
      procedure Release;

      --  Signature form (Config-taking); the Config is the caller's.
      procedure Acquire (Cfg : Config; Status : in out Status_Kind)
        with Post => (if Status'Old /= Ok_Status then Status = Status'Old);
      procedure Try_Acquire (Cfg : Config; Status : in out Status_Kind)
        with Post => (if Status'Old /= Ok_Status then Status = Status'Old);

      --  Conformance check (§6.1): the device view is a Generic_Bus_Claim.
      package As_Signature is new Machine.Generic_Bus_Claim
        (Config      => Config,
         Status_Kind => Status_Kind,
         Acquire     => Acquire,
         Try_Acquire => Try_Acquire,
         Release     => Release);
   end Generic_Device_Claim;

end Machine.Tasking.Bus_Claim;
