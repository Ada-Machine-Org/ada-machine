--  SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
--  Mock_SSP -- one synchronous serial port with two interfaces of one
--  class (README §8.6 Tier B): Motorola SPI and TI synchronous serial, as
--  on a PL022, where changing the frame format needs the port disabled.
--  Two devices hang off it, selected by their chip selects: device A
--  speaks Motorola, device B speaks TI. Each has a small register file
--  (bit 7 of the first byte = read, as Machine.Regmap.Generic_SPI_Binding
--  sends it).
--
--  After every exchange the port reports "not idle" for a few polls (the
--  last frame still shifting out). The mock records every violation it
--  can see: a transfer in the wrong format for the selected device, an
--  Enable while enabled, and a Disable while not idle.
with Machine;      use Machine;
with Machine.SPI;
with Machine.GPIO;

package Mock_SSP
  with SPARK_Mode,
       Abstract_State => (State with External => (Async_Readers, Async_Writers)),
       Initializes    => null
is
   --  Interface control, the arbiter's Apply/Is_Idle.
   procedure Switch (Cfg : Machine.SPI.Config)       --  Disable, Enable (Cfg)
     with Global => (In_Out => State);
   function Is_Idle return Boolean
     with Volatile_Function, Global => (Input => State);

   --  Machine.Blocking.Generic_SPI_Master.
   procedure Exchange (TX         : Byte_Array;
                       RX         : out Byte_Array;
                       Timeout_Ms : Machine.Milliseconds;
                       Status     : in out Machine.SPI.Transaction_Status)
     with Global => (In_Out => State);

   --  Chip selects (active low).
   procedure Set_CS_A (To : Machine.GPIO.Level) with Global => (In_Out => State);
   procedure Set_CS_B (To : Machine.GPIO.Level) with Global => (In_Out => State);

   --  Test controls and observations.
   procedure Fail_Next (S : Machine.SPI.Transaction_Status)
     with Global => (In_Out => State);
   procedure Set_Stuck (Stuck : Boolean)      --  never idle while set
     with Global => (In_Out => State);
   procedure Reset_Counts with Global => (In_Out => State);

   function Switches   return Natural with Volatile_Function, Global => (Input => State);
   function Disables   return Natural with Volatile_Function, Global => (Input => State);
   function Exchanges  return Natural with Volatile_Function, Global => (Input => State);
   function Violations return Natural with Volatile_Function, Global => (Input => State);
   function Active_Format return Machine.SPI.Frame_Format
     with Volatile_Function, Global => (Input => State);
end Mock_SSP;
