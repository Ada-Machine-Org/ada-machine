--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
package body Machine.Async.Bus_Claim
  with SPARK_Mode
is

   --  Shared with interrupt context (an ISR may Try_Acquire, Release,
   --  Cancel or Service), so Volatile, and only ever changed under the
   --  critical section. Async_Readers/Async_Writers only, as in
   --  Machine.Async.SPI. Every read goes alone into a local first
   --  (SPARK RM 7.1.3(9)).
   type Flags is array (Device) of Boolean;
   Claimed : Boolean := False with Volatile, Async_Readers, Async_Writers;
   Holder  : Device  := Device'First
     with Volatile, Async_Readers, Async_Writers;
   Pending : Flags   := (others => False)
     with Volatile, Async_Readers, Async_Writers;
   Last    : Device  := Device'Last          --  first grant goes to 'First
     with Volatile, Async_Readers, Async_Writers;

   --  Written by a requester before its pending flag is set, read by the
   --  granter after it saw the flag; both under the critical section.
   Pending_Cfg : array (Device) of Config := (others => Initial_Config);

   --  Touched only by the holder (Apply runs after the claim is taken),
   --  so not volatile.
   Active_Config : Config := Initial_Config;

   function Next (D : Device) return Device is
     (if D = Device'Last then Device'First else Device'Succ (D));

   --  Anything pending? Called under the critical section.
   function Any_Pending return Boolean
     with Volatile_Function
   is
      P : Boolean;
   begin
      for D in Device loop
         P := Pending (D);
         if P then
            return True;
         end if;
      end loop;
      return False;
   end Any_Pending;

   --  Hand the free bus to the next waiter, round-robin after Last. Never
   --  to Skip (when Use_Skip): Release and Cancel pass the device that is
   --  giving the bus up. That device cannot be pending (Request refuses
   --  it), but saying so here is what lets "not Held (Dev)" be proved.
   procedure Grant_Next (Skip : Device; Use_Skip : Boolean)
     with Post => (if Use_Skip then Held (Skip) = Held'Old (Skip))
   is
      Mask       : Critical.Mask_State;
      Claimed_Now : Boolean;
      Last_Now   : Device;
      D          : Device;
      P          : Boolean;
      Found      : Boolean := False;
      Switch     : Boolean := False;
      Idle_Now   : Boolean;
      Cfg        : Config;
   begin
      Mask := Critical.Enter;
      Claimed_Now := Claimed;
      if Claimed_Now then
         Critical.Leave (Mask);
         return;
      end if;
      Last_Now := Last;
      D := Last_Now;
      for Count in Device loop
         D := Next (D);
         P := Pending (D);
         if P and then not (Use_Skip and then D = Skip) then
            Found := True;
            exit;
         end if;
         pragma Loop_Invariant (not Found);
      end loop;
      if not Found then
         Critical.Leave (Mask);
         return;
      end if;
      Cfg := Pending_Cfg (D);
      if Cfg /= Active_Config then
         Idle_Now := Is_Idle;
         if not Idle_Now then               --  deferred: Service retries
            Critical.Leave (Mask);
            return;
         end if;
         Switch := True;
      end if;
      Claimed     := True;
      Holder      := D;
      Pending (D) := False;
      Last        := D;
      Critical.Leave (Mask);
      if Switch then                        --  as the holder: no guard needed
         Apply (Cfg);
         Active_Config := Cfg;
      end if;
      Held (D) := True;
      On_Grant (D);
   end Grant_Next;

   --  Claim the bus for Dev now if it is free, nobody waits and the
   --  configuration can be applied without waiting. Shared by Try_Acquire
   --  and Request.
   procedure Claim_Now (Dev : Device; Cfg : Config; Got : out Boolean)
     with Post => (if Got then Held (Dev))
   is
      Mask        : Critical.Mask_State;
      Claimed_Now : Boolean;
      Waiting     : Boolean;
      Idle_Now    : Boolean;
      Switch      : Boolean := False;
   begin
      Got := False;
      Mask := Critical.Enter;
      Claimed_Now := Claimed;
      Waiting     := Any_Pending;
      if Claimed_Now or else Waiting then
         Critical.Leave (Mask);
         return;
      end if;
      if Cfg /= Active_Config then
         Idle_Now := Is_Idle;
         if not Idle_Now then
            Critical.Leave (Mask);
            return;
         end if;
         Switch := True;
      end if;
      Claimed := True;
      Holder  := Dev;
      Critical.Leave (Mask);
      if Switch then
         Apply (Cfg);
         Active_Config := Cfg;
      end if;
      Held (Dev) := True;
      Got := True;
   end Claim_Now;

   procedure Try_Acquire (Dev : Device; Cfg : Config;
                          Status : in out Status_Kind)
   is
      Got : Boolean;
   begin
      if Status /= Ok_Status then
         return;                             --  chained: skip if pending
      end if;
      Claim_Now (Dev, Cfg, Got);
      if not Got then
         Status := Busy_Status;
      end if;
   end Try_Acquire;

   procedure Request (Dev     : Device;
                      Cfg     : Config;
                      Granted : out Boolean;
                      Status  : in out Status_Kind)
   is
      Mask        : Critical.Mask_State;
      Claimed_Now : Boolean;
      Holder_Now  : Device;
      Pending_Now : Boolean;
   begin
      Granted := False;
      if Status /= Ok_Status then
         return;
      end if;
      Mask := Critical.Enter;
      Claimed_Now := Claimed;
      Holder_Now  := Holder;
      Pending_Now := Pending (Dev);
      Critical.Leave (Mask);
      if Pending_Now or else (Claimed_Now and then Holder_Now = Dev) then
         Status := Busy_Status;              --  rule 2: one claim per device
         return;
      end if;
      Claim_Now (Dev, Cfg, Granted);
      if Granted then
         return;
      end if;
      --  Queue. Between the two sections only an ISR can have run, and
      --  an ISR does not request for this device (its driver is ours),
      --  so the slot is still free.
      Mask := Critical.Enter;
      Pending_Cfg (Dev) := Cfg;
      Pending (Dev)     := True;
      Critical.Leave (Mask);
   end Request;

   procedure Release (Dev : Device) is
      Mask        : Critical.Mask_State;
      Claimed_Now : Boolean;
      Holder_Now  : Device;
      Mine        : Boolean;
   begin
      Mask := Critical.Enter;
      Claimed_Now := Claimed;
      Holder_Now  := Holder;
      Mine := Claimed_Now and then Holder_Now = Dev;
      if Mine then
         Claimed := False;
      end if;
      Critical.Leave (Mask);
      Held (Dev) := False;
      if Mine then
         Grant_Next (Skip => Dev, Use_Skip => True);
      end if;
   end Release;

   procedure Cancel (Dev : Device; Was_Granted : out Boolean) is
      Mask        : Critical.Mask_State;
      Claimed_Now : Boolean;
      Holder_Now  : Device;
      Pending_Now : Boolean;
   begin
      Mask := Critical.Enter;
      Pending_Now := Pending (Dev);
      Claimed_Now := Claimed;
      Holder_Now  := Holder;
      if Pending_Now then
         Pending (Dev) := False;
      end if;
      Critical.Leave (Mask);
      Was_Granted := not Pending_Now
                     and then Claimed_Now and then Holder_Now = Dev;
      if Was_Granted then
         Release (Dev);
      else
         Held (Dev) := False;
         if Pending_Now then                 --  the bus may be free and
            Grant_Next (Skip => Dev, Use_Skip => True);  --  waiting on Dev
         end if;
      end if;
   end Cancel;

   procedure Service is
   begin
      Grant_Next (Skip => Device'First, Use_Skip => False);
   end Service;

   function Is_Claimed return Boolean is
      Now : constant Boolean := Claimed;
   begin
      return Now;
   end Is_Claimed;

   function Is_Pending (Dev : Device) return Boolean is
      Now : constant Boolean := Pending (Dev);
   begin
      return Now;
   end Is_Pending;

   package body Generic_Device_Claim
     with SPARK_Mode
   is
      procedure Acquire (Status : in out Status_Kind) is
      begin
         Bus_Claim.Try_Acquire (Dev, Device_Config, Status);
      end Acquire;

      procedure Try_Acquire (Status : in out Status_Kind) is
      begin
         Bus_Claim.Try_Acquire (Dev, Device_Config, Status);
      end Try_Acquire;

      procedure Request (Granted : out Boolean; Status : in out Status_Kind) is
      begin
         Bus_Claim.Request (Dev, Device_Config, Granted, Status);
      end Request;

      procedure Cancel (Was_Granted : out Boolean) is
      begin
         Bus_Claim.Cancel (Dev, Was_Granted);
      end Cancel;

      procedure Release is
      begin
         Bus_Claim.Release (Dev);
      end Release;

      procedure Acquire (Cfg : Config; Status : in out Status_Kind) is
      begin
         Bus_Claim.Try_Acquire (Dev, Cfg, Status);
      end Acquire;

      procedure Try_Acquire (Cfg : Config; Status : in out Status_Kind) is
      begin
         Bus_Claim.Try_Acquire (Dev, Cfg, Status);
      end Try_Acquire;
   end Generic_Device_Claim;

end Machine.Async.Bus_Claim;
