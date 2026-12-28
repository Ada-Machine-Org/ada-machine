--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Mock_Async_Port -- the peripheral side of the async bus-claim check
--  (TODO.md #13): three devices on one SPI port, the port's Apply and
--  Is_Idle with a scripted idle state, and On_Grant, which logs every
--  grant in order. The mock records violations it can see: Apply while
--  the shifter is busy, and a grant while the bus was not free.
with Machine.SPI;

package Mock_Async_Port
  with SPARK_Mode,
       Abstract_State => (State with External => (Async_Readers, Async_Writers)),
       Initializes    => null
is
   type Peer is (Sensor, Display, Radio);

   procedure Apply (Cfg : Machine.SPI.Config) with Global => (In_Out => State);
   function Is_Idle return Boolean
     with Volatile_Function, Global => (Input => State);
   procedure On_Grant (Dev : Peer) with Global => (In_Out => State);

   --  Test controls and observations.
   procedure Set_Idle (Idle : Boolean) with Global => (In_Out => State);
   procedure Reset with Global => (In_Out => State);
   function Grants return Natural
     with Volatile_Function, Global => (Input => State);
   function Grant (N : Positive) return Peer            --  N-th grant
     with Volatile_Function, Global => (Input => State);
   function Applies return Natural
     with Volatile_Function, Global => (Input => State);
   function Active_Format return Machine.SPI.Frame_Format
     with Volatile_Function, Global => (Input => State);
   function Violations return Natural
     with Volatile_Function, Global => (Input => State);
end Mock_Async_Port;
