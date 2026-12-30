--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  §8.5 bus claim, blocking execution model: one arbiter per shared bus
--  (D7), instantiated by the application or the L6 board description --
--  never by a driver. The claim is a flag guarded by the §14.4 critical
--  section; Acquire spins on it up to Timeout_Ms, Try_Acquire (the ISR
--  form, rule 3) does not wait at all.
--
--  Single-threaded blocking code can only meet a held bus when an ISR
--  took it (through Try_Acquire) and has not released it yet, or when a
--  driver re-acquires a bus it already holds. The second is a contract
--  violation (rule 2: non-recursive) and simply times out here; the proof
--  that it does not happen lives in the caller (see the regmap bindings'
--  ghost Claimed), because a Pre on Acquire would leak into every
--  instance reached through a generic formal chain -- the same reason
--  Machine.Async.SPI resets its ghost In_Critical instead of requiring it.
--
--  Configuration: the arbiter remembers the active Config (starting at
--  Initial_Config, the state the bus was enabled in) and calls Apply only
--  when the claimant asks for a different one -- and only after Is_Idle,
--  so a peripheral with several interfaces (README §8.6 Tier B) is never
--  switched under a frame still in flight. If it does not become idle in
--  time, Acquire gives the claim back and reports Timed_Out.
with Machine.Generic_Critical_Section, Machine.Generic_Clock,
     Machine.Generic_Bus_Claim;
generic
   type Config is private;              --  Machine.I2C.Config, Machine.SPI.Config
   type Status_Kind is (<>);            --  the class's Transaction_Status
   Ok_Status        : Status_Kind;      --  ... and its three relevant values
   Busy_Status      : Status_Kind;
   Timed_Out_Status : Status_Kind;
   with package Critical is new Machine.Generic_Critical_Section (<>);
                                    --  §14.4: guards the claim flag vs. ISRs
   with package Clock is new Machine.Generic_Clock (<>);
                                    --  time base for Acquire's timeout
   Initial_Config : Config;         --  the configuration the bus is enabled in
   with procedure Apply (Cfg : Config) is null;
                                    --  reconfigure the L2 peripheral; default:
                                    --  one configuration only, nothing to do.
                                    --  For a peripheral with several
                                    --  interfaces (§8.6 Tier B) this is
                                    --  "Disable the old, Enable (Cfg) the new"
   with function Is_Idle return Boolean is Machine.Blocking.Always_Idle;
                                    --  shifter idle? Apply runs only once this
                                    --  holds: the last holder's final frame may
                                    --  still be shifting out after Release
   Timeout_Ms : Milliseconds := 100;     --  Acquire's wait (claim + idle);
                                    --  0 = Busy at once
package Machine.Blocking.Bus_Claim
  with SPARK_Mode
is

   --  Ghost model of the claim (rule 4): True between a successful
   --  Acquire/Try_Acquire and the matching Release. Ghost + Boolean:
   --  removed from the binary.
   Held : Boolean := False with Ghost;

   procedure Acquire (Cfg : Config; Status : in out Status_Kind)
     with Post => (if Status'Old /= Ok_Status
                   then Status = Status'Old)                 --  §7.1 rule 1
                  and then (if Status = Ok_Status then Held)
                  and then Status in Ok_Status | Busy_Status
                                   | Timed_Out_Status | Status'Old;

   procedure Try_Acquire (Cfg : Config; Status : in out Status_Kind)
     with Post => (if Status'Old /= Ok_Status
                   then Status = Status'Old)
                  and then (if Status = Ok_Status then Held)
                  and then Status in Ok_Status | Busy_Status | Status'Old;

   procedure Release
     with Post => not Held;

   --  Observation for tests and diagnostics: is the bus claimed right now?
   function Is_Claimed return Boolean with Volatile_Function;

   --  Conformance check (§6.1): the arbiter is a Generic_Bus_Claim.
   package As_Signature is new Machine.Generic_Bus_Claim
     (Config      => Config,
      Status_Kind => Status_Kind,
      Acquire     => Acquire,
      Try_Acquire => Try_Acquire,
      Release     => Release);

   --  Per-device view: binds one device's Config, so the result matches
   --  the "Acquire (Status) / Release" null-object formals a driver or a
   --  regmap binding takes (README §8.5, §14.1). One instance per device
   --  on the bus, all over the same arbiter. A driver used from interrupt
   --  context is wired with Try_Acquire as its Acquire (rule 3).
   generic
      Device_Config : Config;
   package Generic_Device_Claim
     with SPARK_Mode
   is
      procedure Acquire (Status : in out Status_Kind)
        with Post => (if Status'Old /= Ok_Status then Status = Status'Old)
                     and then (if Status = Ok_Status then Held);
      procedure Try_Acquire (Status : in out Status_Kind)
        with Post => (if Status'Old /= Ok_Status then Status = Status'Old)
                     and then (if Status = Ok_Status then Held);
      procedure Release
        with Post => not Held;
   end Generic_Device_Claim;

end Machine.Blocking.Bus_Claim;
