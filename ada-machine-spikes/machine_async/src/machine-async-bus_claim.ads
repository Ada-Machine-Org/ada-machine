--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  §8.5 bus claim, asynchronous execution model: one arbiter per shared
--  bus (D7), instantiated by the application or the L6 board description,
--  never by a driver. Nothing here waits.
--
--  Two ways to get the bus:
--  * Try_Acquire: granted now, or Busy at once. The only form an ISR may
--    use (rule 3), and what a driver that cannot queue takes as its
--    Acquire formal.
--  * Request: granted now (Granted = True), or queued; the grant then
--    arrives later through the On_Grant formal, exactly once, from
--    whichever context frees the bus (Release, Cancel or Service). This
--    is the "grant completion" of §8.5, delivered like every other
--    completion (§8.2): a generic formal procedure, no access types.
--
--  Queue depth (README §19 Q12): one slot per device, no more. A claim is
--  non-recursive (rule 2), so a device has at most one outstanding
--  request, and the devices on a bus are a static set, the discrete
--  Device formal. The "queue" is a pending flag per device, so it cannot
--  overflow and needs no depth parameter. Grants go round-robin, starting
--  after the last holder: a waiter is passed over at most once by every
--  other device, so its wait is bounded by (devices - 1) tenures. A
--  Try_Acquire never jumps the queue: while anything is pending it gets
--  Busy.
--
--  Configuration and interfaces (§8.6 Tier B), as in the blocking
--  arbiter: Apply runs only when the next holder's Config differs from
--  the active one, and only once Is_Idle holds. The async arbiter cannot
--  wait for that, so a grant that needs a switch while the shifter is
--  still busy is *deferred*: the bus stays free, nothing is changed, and
--  the application calls Service once the shifter is idle (from the
--  peripheral's transmit-complete interrupt, or its main loop). With the
--  default Is_Idle (always idle) no grant is ever deferred.
--
--  On_Grant runs in the context that freed the bus, possibly an ISR, and
--  outside the critical section. It must be bounded and must not call
--  back into this arbiter: record the grant, or start the transfer whose
--  completion releases the bus later.
with Machine.Generic_Critical_Section, Machine.Generic_Bus_Claim;
generic
   type Config is private;              --  Machine.I2C.Config, Machine.SPI.Config
   type Status_Kind is (<>);            --  the class's Transaction_Status
   Ok_Status   : Status_Kind;           --  ... and its two relevant values
   Busy_Status : Status_Kind;
   type Device is (<>);                 --  the claimants on this bus
   with package Critical is new Machine.Generic_Critical_Section (<>);
                                    --  §14.4: the arbiter's state is shared
                                    --  with interrupt context
   Initial_Config : Config;         --  the configuration the bus is enabled in
   with procedure Apply (Cfg : Config) is null;
                                    --  reconfigure the L2 peripheral; bounded,
                                    --  may run in ISR context
   with function Is_Idle return Boolean is Machine.Async.Always_Idle;
                                    --  shifter idle? Apply runs only then
   with procedure On_Grant (Dev : Device) is null;
                                    --  a queued Request was granted; see above.
                                    --  Default: nobody uses Request
package Machine.Async.Bus_Claim
  with SPARK_Mode
is

   --  Ghost model of the claims (rule 4), one per device: True between a
   --  grant and the matching Release or Cancel. Ghost: no code.
   Held : array (Device) of Boolean := (others => False) with Ghost;

   procedure Try_Acquire (Dev : Device; Cfg : Config;
                          Status : in out Status_Kind)
     with Post => (if Status'Old /= Ok_Status
                   then Status = Status'Old)                 --  §7.1 rule 1
                  and then (if Status = Ok_Status then Held (Dev))
                  and then Status in Ok_Status | Busy_Status | Status'Old;

   --  Granted now, or queued for On_Grant (Dev). Busy if Dev already
   --  holds the bus or already waits for it (rule 2), with nothing
   --  queued. A pending status skips the call (Granted = False).
   procedure Request (Dev     : Device;
                      Cfg     : Config;
                      Granted : out Boolean;
                      Status  : in out Status_Kind)
     with Post => (if Status'Old /= Ok_Status
                   then Status = Status'Old and then not Granted)
                  and then (if Granted then Held (Dev) and then Status = Ok_Status)
                  and then Status in Ok_Status | Busy_Status | Status'Old;

   --  Teardown (§7.1 rules 7/8): no status, never skipped. Gives the bus
   --  up if Dev holds it, and grants it to the next waiter. A Release by
   --  a device that does not hold the bus changes nothing.
   procedure Release (Dev : Device)
     with Post => not Held (Dev);

   --  Withdraw Dev's claim, e.g. on a driver-side timeout. A pending
   --  request is dropped and On_Grant (Dev) will not come. If the grant
   --  already happened (On_Grant (Dev) has run), Was_Granted is True and
   --  the bus is released as by Release.
   procedure Cancel (Dev : Device; Was_Granted : out Boolean)
     with Post => not Held (Dev);

   --  Retry a grant that was deferred because the shifter was not idle.
   --  Harmless at any time; call it when the shifter becomes idle.
   procedure Service;

   --  Observations for tests and diagnostics.
   function Is_Claimed return Boolean with Volatile_Function;
   function Is_Pending (Dev : Device) return Boolean with Volatile_Function;

   --  Per-device view: binds one device and its Config, so the result
   --  matches the "Acquire (Status) / Release" null-object formals a
   --  driver or a regmap binding takes (README §8.5, §14.1). Acquire here
   --  never waits (the async model never does): it is Try_Acquire.
   generic
      Dev           : Device;
      Device_Config : Config;
   package Generic_Device_Claim
     with SPARK_Mode
   is
      procedure Acquire (Status : in out Status_Kind)
        with Post => (if Status'Old /= Ok_Status then Status = Status'Old)
                     and then (if Status = Ok_Status then Held (Dev));
      procedure Try_Acquire (Status : in out Status_Kind)
        with Post => (if Status'Old /= Ok_Status then Status = Status'Old)
                     and then (if Status = Ok_Status then Held (Dev));
      procedure Request (Granted : out Boolean; Status : in out Status_Kind)
        with Post => (if Status'Old /= Ok_Status
                      then Status = Status'Old and then not Granted)
                     and then (if Granted then Held (Dev));
      procedure Cancel (Was_Granted : out Boolean)
        with Post => not Held (Dev);
      procedure Release
        with Post => not Held (Dev);

      --  The signature's form, Config given per call (same semantics).
      procedure Acquire (Cfg : Config; Status : in out Status_Kind);
      procedure Try_Acquire (Cfg : Config; Status : in out Status_Kind);

      --  Conformance check (§6.1): each device's view is a
      --  Generic_Bus_Claim.
      package As_Signature is new Machine.Generic_Bus_Claim
        (Config      => Config,
         Status_Kind => Status_Kind,
         Acquire     => Acquire,
         Try_Acquire => Try_Acquire,
         Release     => Release);
   end Generic_Device_Claim;

end Machine.Async.Bus_Claim;
