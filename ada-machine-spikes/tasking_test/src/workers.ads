--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Workers -- one task per device, plus a prober above the default
--  priority. The main task sets the scenario and lets the workers go
--  (Start); each worker runs it once and reports back (Finished).
--  Ravenscar: library-level tasks that never terminate, suspension
--  objects to start them, protected objects for everything shared.
with System;
with Mock_Tasking_Port; use Mock_Tasking_Port;

package Workers
  with SPARK_Mode => Off     --  test harness; the arbiter is proved via Tasking_Bus
is
   type Scenario is (Stress, Order, Ceiling);

   Rounds : constant := 300;  --  Acquire/Release cycles per worker in Stress

   procedure Start (S : Scenario; Who : Peer);
   procedure Start_Prober;
   function Finished return Natural;          --  scenario runs completed

   function Failures return Natural;          --  Acquire not Ok
   function Mismatches return Natural;        --  held, but port not switched
   function Granted (Dev : Peer) return Natural;

   --  Order scenario: the devices in the order they got the bus.
   function Order_Log return String;
   procedure Clear;

   --  Ceiling scenario.
   function Prober_Ceiling_Error return Boolean;  --  Program_Error, low ceiling
   function Prober_High_Ok return Boolean;        --  Ok under the default one

   Prober_Priority : constant System.Priority := System.Default_Priority + 1;
end Workers;
