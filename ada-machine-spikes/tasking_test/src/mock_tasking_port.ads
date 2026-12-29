--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Mock_Tasking_Port -- the peripheral side of the tasking bus-claim check
--  (TODO.md #13): one SPI port with two interfaces, shared by real tasks.
--  The state is one protected object, so every task sees the same port.
--
--  Is_Idle follows a real clock: Frame_Sent marks the last frame as still
--  shifting out for a while, as a USART's transmitter does after the
--  holder has already released the bus. The mock counts what it can see
--  going wrong: Apply while a frame is shifting out, and two holders on
--  the port at once (Enter/Leave, called by the test's holders).
with Machine.SPI;

package Mock_Tasking_Port
  with SPARK_Mode,
       Abstract_State => (State with Synchronous,
                                   External => (Async_Readers, Async_Writers)),
       Initializes    => State
is
   type Peer is (Sensor, Display, Radio);

   procedure Apply (Cfg : Machine.SPI.Config) with Global => (In_Out => State);
   function Is_Idle return Boolean
     with Volatile_Function, Global => (Input => State);

   --  Test controls and observations.
   procedure Frame_Sent (Shift_Us : Natural) with Global => (In_Out => State);
   procedure Hold_Busy (Busy : Boolean) with Global => (In_Out => State);
   procedure Enter (Dev : Peer) with Global => (In_Out => State);
   procedure Leave (Dev : Peer) with Global => (In_Out => State);
   procedure Reset with Global => (In_Out => State);
   function Applies return Natural
     with Volatile_Function, Global => (Input => State);
   function Active_Format return Machine.SPI.Frame_Format
     with Volatile_Function, Global => (Input => State);
   function Overlaps return Natural
     with Volatile_Function, Global => (Input => State);
   function Violations return Natural
     with Volatile_Function, Global => (Input => State);
end Mock_Tasking_Port;
